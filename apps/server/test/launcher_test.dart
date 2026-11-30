import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import '../../client/lib/shared/local_server.dart';

void main() {
  late Directory build;
  late String executable;
  late Directory data;
  final servers = <LocalServer>[];

  setUpAll(() async {
    build = await Directory.systemTemp.createTemp('dpad-launcher-build-');
    final result = await Process.run(Platform.resolvedExecutable, [
      'build',
      'cli',
      '--target',
      'bin/dPad_server.dart',
      '-o',
      build.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    executable =
        '${build.path}/bundle/bin/dPad_server${Platform.isWindows ? '.exe' : ''}';
  });
  tearDownAll(() => build.delete(recursive: true));
  setUp(() async {
    data = await Directory.systemTemp.createTemp('dpad-launcher-data-');
  });
  tearDown(() async {
    for (final server in servers.reversed) {
      await server.stop();
    }
    servers.clear();
    await data.delete(recursive: true);
  });
  Future<int> freePort() async {
    final socket = await ServerSocket.bind('127.0.0.1', 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  LocalServer launcher(int port, {String? directory, String? binary}) {
    final server = LocalServer(
      executable: binary ?? executable,
      dataDirectory: directory ?? data.path,
      port: port,
    );
    servers.add(server);
    return server;
  }

  test(
    'hospeda base fictícia apenas em loopback e mantém a instalação separada',
    () async {
      final host = LocalHost();
      addTearDown(() async {
        await host.stop();
        final demo = Directory('${data.path}.test');
        if (await demo.exists()) await demo.delete(recursive: true);
      });
      final normalPort = await freePort(), demoPort = await freePort();
      Future<Uri> start(int port, {bool testMode = false}) => host.start(
        executable: executable,
        dataDirectory: data.path,
        port: port,
        testMode: testMode,
      );
      final normal = await start(normalPort);
      await expectLater(start(demoPort, testMode: true), throwsStateError);
      expect(host.address, normal);
      await host.stop();
      final demo = await start(demoPort, testMode: true);
      final health = jsonDecode((await http.get(demo.resolve('/health'))).body);
      expect(health['listen'], '127.0.0.1');
      expect(health['test'], true);
      final login = await http.post(
        demo.resolve('/api/v1/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'login': 'admin', 'password': 'dpad-demo-2026'}),
      );
      expect(login.statusCode, 200, reason: login.body);
      final token = jsonDecode(login.body)['token'];
      final students = await http.get(
        demo.resolve('/api/v1/students'),
        headers: {'Authorization': 'Bearer $token'},
      );
      expect(students.statusCode, 200);
      expect(jsonDecode(students.body), hasLength(1000));
      await host.stop();
      final original = await start(normalPort);
      final status = await http.get(original.resolve('/api/v1/auth/status'));
      expect(jsonDecode(status.body)['setupRequired'], true);
    },
  );

  test(
    'troca a porta controlada e recupera a anterior se a nova estiver ocupada',
    () async {
      final host = LocalHost();
      addTearDown(host.stop);
      final first = await freePort();
      final second = await freePort();
      Future<Uri> start(int port) => host.start(
        executable: executable,
        dataDirectory: data.path,
        port: port,
      );
      final old = await start(first);
      final current = await start(second);
      expect(current.port, second);
      expect(
        await http
            .get(current.resolve('/health'))
            .then((r) => jsonDecode(r.body)['port']),
        second,
      );
      await expectLater(
        http.get(old.resolve('/health')),
        throwsA(isA<http.ClientException>()),
      );
      final occupied = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => occupied.close(force: true));
      occupied.listen((r) {
        r.response.write('Outra aplicação');
        r.response.close();
      });
      await expectLater(start(occupied.port), throwsException);
      expect(host.address, current);
      expect((await http.get(current.resolve('/health'))).statusCode, 200);
      expect(
        (await http.get(Uri.parse('http://127.0.0.1:${occupied.port}/health')))
            .body,
        'Outra aplicação',
      );
      await host.stop();
    },
  );

  test('inicia, aguarda saúde própria, evita partida concorrente e persiste após reiniciar', () async {
    final port = await freePort();
    final server = launcher(port);
    await Future.wait([server.start(), server.start()]);
    final url = server.address;
    final health = jsonDecode((await http.get(url.resolve('/health'))).body);
    expect(health['instance'], isNotEmpty);
    expect(health['listen'], '0.0.0.0');
    expect(health['port'], port);
    final addresses = List<String>.from(health['addresses']);
    if (addresses.isNotEmpty) {
      final lan = await http.get(Uri.parse(addresses.first).resolve('/health'));
      expect(lan.statusCode, 200);
      expect(jsonDecode(lan.body)['instance'], health['instance']);
    }
    final configured = await http.post(
      url.resolve('/api/v1/auth/setup'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': 'Operador do teste',
        'login': 'operador',
        'password': 'senha longa de teste',
      }),
    );
    expect(configured.statusCode, 201, reason: configured.body);
    final token = jsonDecode(configured.body)['token'];
    final created = await http.post(
      url.resolve('/api/v1/folders'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'name': 'Pasta do launcher'}),
    );
    expect(created.statusCode, 201);
    final id = jsonDecode(created.body)['id'];
    await server.stop();
    await expectLater(
      http.get(url.resolve('/health')),
      throwsA(isA<http.ClientException>()),
    );
    await server.start();
    final rows = jsonDecode(
      (await http.get(
        url.resolve('/api/v1/folders'),
        headers: {'Authorization': 'Bearer $token'},
      )).body,
    ) as List;
    expect(rows.any((f) => f['id'] == id), true);
  });
  test('porta ocupada não é confundida com o processo iniciado', () async {
    final port = await freePort();
    final first = launcher(port);
    await first.start();
    final other = Directory('${data.path}/outra-instalacao');
    await expectLater(
      launcher(port, directory: other.path).start(),
      throwsA(predicate((e) => e.toString().contains('ocupada'))),
    );
    expect((await http.get(first.address.resolve('/health'))).statusCode, 200);
  });
  test('trava de dados impede outra instância em outra porta', () async {
    final first = launcher(await freePort());
    await first.start();
    await expectLater(
      launcher(await freePort()).start(),
      throwsA(predicate((e) => e.toString().contains('Outra instância'))),
    );
    expect((await http.get(first.address.resolve('/health'))).statusCode, 200);
  });
  test(
    'executável ausente gera erro e permite encerrar sem processo',
    () async {
      final server = launcher(await freePort(), binary: '${data.path}/ausente');
      await expectLater(
        server.start(),
        throwsA(predicate((e) => e.toString().contains('ausente'))),
      );
      await server.stop();
    },
  );
}
