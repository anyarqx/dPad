import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

import '../lib/src/database.dart';
import '../lib/src/store.dart';
import '../lib/src/app.dart';
import '../lib/src/auth.dart';

void main() {
  late Directory dir;
  late Database db;
  late Store store;
  late HttpServer server;
  late String base;
  ({String salt, String hash})? credential;
  final tokens = <String, String>{};
  Future<void> issueSessions() async {
    final auth = Auth(store);
    tokens.clear();
    for (final row in await db.rows('SELECT user FROM credentials')) {
      final id = row['user'] as String;
      tokens[id] = (await auth.issue(id))['token'];
    }
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('dpad-test-');
    db = Database(File('${dir.path}/db.sqlite'));
    final files = Directory('${dir.path}/files');
    await files.create();
    store = Store(db, files);
    await store.seed(test: true);
    final hash = credential ??= await Auth(store)
        .hashPassword('dpad-demo-2026');
    for (final row in await db.rows('SELECT id FROM users')) {
      await db.exec(
        'INSERT INTO credentials(user,login,salt,password_hash) VALUES (?,?,?,?)',
        [row['id'], row['id'], hash.salt, hash.hash],
      );
    }
    await issueSessions();
    server = await io.serve(buildHandler(store), '127.0.0.1', 0);
    base = 'http://127.0.0.1:${server.port}/api/v1';
  });
  tearDown(() async {
    await server.close(force: true);
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<http.Response> call(
    String method,
    String path, {
    String user = 'aluno',
    Map<String, dynamic>? data,
  }) async {
    final r = http.Request(method, Uri.parse('$base/$path'))
      ..headers.addAll({
        'Content-Type': 'application/json',
        if (tokens.containsKey(user)) 'Authorization': 'Bearer ${tokens[user]}',
      });
    if (data != null) r.body = jsonEncode(data);
    return http.Response.fromStream(await r.send());
  }

  Future<Map<String, dynamic>> create(String name, {String? parent}) async {
    final r = await call(
      'POST',
      'folders',
      data: {'name': name, 'parent': parent},
    );
    expect(r.statusCode, 201);
    return jsonDecode(r.body);
  }

  test(
    'cadastro docente, disciplinas, horário e acesso usam o mesmo registro',
    () async {
      Future<Map<String, dynamic>> post(
        String path,
        Map<String, dynamic> data, {
        String user = 'secretaria',
      }) async {
        final response = await call('POST', path, user: user, data: data);
        expect(response.statusCode, 201, reason: response.body);
        return Map<String, dynamic>.from(jsonDecode(response.body));
      }

      final subject = await post('subjects', {'name': 'Matemática aplicada'});
      final person = await post('teachers', {
        'name': 'Marcela Fictícia',
        'subjects': [subject['id']],
      });
      final id = person['id'];
      final available = jsonDecode(
        (await call('GET', 'teachers', user: 'secretaria')).body,
      ) as List;
      final teacher = available.singleWhere((row) => row['id'] == id);
      expect(teacher['subjects'], [subject['id']]);
      expect(teacher['login'], isNull);
      expect(
        (await call(
          'POST',
          'teachers/$id/account',
          user: 'secretaria',
          data: {},
        )).statusCode,
        403,
      );
      final course = await post('courses', {
        'name': 'Curso de teste de vínculo',
        'modality': 'Integrado',
      });
      await post('components', {
        'course': course['id'],
        'phase': 'Fase 1',
        'subject': subject['id'],
        'hours': 30,
        'lesson_minutes': 50,
      });
      final group = await post('classes', {
        'course': course['id'],
        'name': 'T1',
        'school_year': 2026,
        'period_label': 'Anual',
        'grade': 'Fase 1',
        'shift': 'Matutino',
        'capacity': 30,
      });
      final journals = jsonDecode(
        (await call(
          'GET',
          "classes/${group['id']}/journals",
          user: 'secretaria',
        )).body,
      ) as List;
      final journal = journals.single['id'];
      await post('schedule', {
        'journal': journal,
        'weekday': 1,
        'start_minute': 420,
        'end_minute': 470,
        'valid_from': '2026-01-01',
        'valid_to': '2026-12-31',
        'room': 'Sala 2',
        'teacher_ids': [id],
      });
      final rows = jsonDecode(
        (await call(
          'GET',
          "classes/${group['id']}/schedule",
          user: 'secretaria',
        )).body,
      ) as List;
      expect(rows.single['teacher_name'], 'Marcela Fictícia');
      final planned = jsonDecode(
        (await call('GET', 'journals/$journal', user: 'admin')).body,
      );
      expect(planned['planned_slots'].single['start_minute'], 420);
      final repeated = await call(
        'POST',
        'schedule/apply',
        user: 'secretaria',
        data: {
          'classes': [group['id']],
          'slots': [
            {
              'component': journals.single['component'],
              'weekday': 1,
              'start_minute': 420,
              'end_minute': 470,
              'valid_from': '2026-01-01',
              'valid_to': '2026-12-31',
            },
          ],
        },
      );
      expect(repeated.statusCode, 200, reason: repeated.body);
      expect(jsonDecode(repeated.body)['ids'], [rows.single['id']]);
      final after = jsonDecode(
        (await call(
          'GET',
          "classes/${group['id']}/schedule",
          user: 'secretaria',
        )).body,
      ) as List;
      expect(after.single['room'], 'Sala 2');
      final account = await post('teachers/$id/account', {
        'login': 'marcela.teste',
        'password': 'senha de exemplo temporária',
      }, user: 'admin');
      expect(account['id'], id);
      final login = await call(
        'POST',
        'auth/login',
        data: {
          'login': 'marcela.teste',
          'password': 'senha de exemplo temporária',
        },
      );
      expect(login.statusCode, 200, reason: login.body);
      expect(jsonDecode(login.body)['user']['id'], id);
    },
  );

  test('dados fictícios usam login, permissões e saída reais', () async {
    expect((await call('GET', 'bootstrap', user: 'local')).statusCode, 401);
    final byProfile = await http.get(
      Uri.parse('$base/bootstrap'),
      headers: {'X-Profile': 'admin'},
    );
    expect(byProfile.statusCode, 401);
    final login = await call(
      'POST',
      'auth/login',
      data: {'login': 'aluno', 'password': 'dpad-demo-2026'},
    );
    expect(login.statusCode, 200, reason: login.body);
    tokens['aluno'] = jsonDecode(login.body)['token'];
    final response = await call('GET', 'bootstrap');
    expect(response.statusCode, 200, reason: response.body);
    final session = jsonDecode(response.body)['session'];
    expect(session['test'], isTrue);
    expect(session['user']['role'], 'aluno');
    expect((await call('GET', 'accounts')).statusCode, 403);
    expect((await call('POST', 'auth/logout')).statusCode, 200);
    expect((await call('GET', 'bootstrap')).statusCode, 401);
    tokens['aluno'] = jsonDecode(
      (await call(
        'POST',
        'auth/login',
        data: {'login': 'aluno', 'password': 'dpad-demo-2026'},
      )).body,
    )['token'];
    expect(
      (await call(
        'POST',
        'auth/password',
        data: {
          'oldPassword': 'dpad-demo-2026',
          'newPassword': 'senha alterada pelo aluno',
        },
      )).statusCode,
      200,
    );
    expect((await call('GET', 'session')).statusCode, 401);
    expect(
      (await call(
        'POST',
        'auth/login',
        data: {'login': 'aluno', 'password': 'senha alterada pelo aluno'},
      )).statusCode,
      200,
    );
  });

  test(
    'contas e manutenção do ambiente de testes exigem administração',
    () async {
      expect((await call('GET', 'accounts')).statusCode, 403);
      expect((await call('GET', 'maintenance/backups')).statusCode, 403);
      final response = await call('GET', 'accounts', user: 'admin');
      expect(response.statusCode, 200, reason: response.body);
      final rows = jsonDecode(response.body) as List;
      expect(rows.any((row) => row['id'] == 'secretaria'), isTrue);
      expect(rows.every((row) => row['login'] != null), isTrue);
      expect(
        (await call('GET', 'maintenance/backups', user: 'admin')).statusCode,
        200,
      );
    },
  );

  test('backup incluído, PDFs após reposição e auditoria preservada', () async {
    final listed = await call('GET', 'maintenance/backups', user: 'admin');
    expect(listed.statusCode, 200, reason: listed.body);
    final bundled = (jsonDecode(listed.body) as List).singleWhere(
      (row) => row['bundled'] == true,
    );
    expect(bundled['counts']['students'], 1000);
    expect((await call('GET', 'maintenance/audit')).statusCode, 403);

    final folder = await create('Registro de auditoria');
    final inspection = await call(
      'POST',
      'maintenance/backups/${bundled['id']}/inspect',
      user: 'admin',
    );
    expect(inspection.statusCode, 201, reason: inspection.body);
    final restored = await call(
      'POST',
      'maintenance/restore/${jsonDecode(inspection.body)['id']}',
      user: 'admin',
      data: {'confirmation': 'RESTAURAR'},
    );
    expect(restored.statusCode, 200, reason: restored.body);
    expect((await call('GET', 'session', user: 'admin')).statusCode, 401);
    await issueSessions();
    final before = jsonDecode(
      (await call('GET', 'documents', user: 'admin')).body,
    ) as List;
    expect(before, isNotEmpty);
    final reset = await call(
      'POST',
      'reset',
      user: 'admin',
      data: {'confirmation': 'RESTAURAR'},
    );
    expect(reset.statusCode, 200, reason: reset.body);
    await issueSessions();
    final content = await call(
      'GET',
      "documents/${before.first['id']}/content",
      user: 'admin',
    );
    expect(content.statusCode, 200, reason: content.body);
    expect(content.bodyBytes, isNotEmpty);
    final log = await call('GET', 'maintenance/audit', user: 'admin');
    final events = jsonDecode(log.body)['items'] as List;
    expect(
      events.any(
        (row) =>
            row['actor'] == 'aluno' &&
            row['target'] == folder['id'] &&
            row['action'] == 'create',
      ),
      isTrue,
    );
    expect(
      events.map((row) => row['action']),
      containsAll(['restore', 'reset_sample', 'download']),
    );
  });

  test(
    'grade única aplica horários a várias turmas e reverte o lote em conflito',
    () async {
      Future<Map<String, dynamic>> post(
        String path,
        Map<String, dynamic> fields,
      ) async {
        final result = await call('POST', path, user: 'admin', data: fields);
        expect(result.statusCode, 201, reason: result.body);
        return jsonDecode(result.body);
      }

      final year = DateTime.now().year;
      final course = await post('courses', {
        'name': 'Curso integrado de teste',
        'modality': 'Integrado',
      });
      final subject = await post('subjects', {'name': 'Fundamentos'});
      final component = await post('components', {
        'course': course['id'],
        'subject': subject['id'],
        'phase': '1',
        'hours': 40,
        'lesson_minutes': 50,
      });
      final model = await post('period-models', {
        'name': 'Matutino de teste',
        'valid_from': '$year-01-01',
        'valid_to': '$year-12-31',
        'periods': [
          {'label': 'Primeira aula', 'start_minute': 450, 'end_minute': 500},
        ],
      });
      final group = {
        'course': course['id'],
        'school_year': year,
        'period_label': '$year.1',
        'grade': '1',
        'shift': 'Matutino',
        'capacity': 20,
      };
      final first = await post('classes', {
        ...group,
        'name': 'A',
        'period_model': model['id'],
      });
      final second = await post('classes', {...group, 'name': 'B'});
      final values = {
        'component': component['id'],
        'weekday': 1,
        'start_minute': 450,
        'end_minute': 500,
        'valid_from': '$year-01-01',
        'valid_to': '$year-12-31',
        'room': 'Sala principal',
      };
      final batch = {
        'classes': [first['id'], second['id']],
        'source_class': first['id'],
        'slots': [values],
      };
      final copied = await call(
        'POST',
        'schedule/apply',
        user: 'admin',
        data: batch,
      );
      expect(copied.statusCode, 200, reason: copied.body);
      expect(jsonDecode(copied.body)['ids'], hasLength(2));
      Future<dynamic> grid(Map group) async => jsonDecode(
        (await call(
          'GET',
          "classes/${group['id']}/schedule?grid=true",
          user: 'admin',
        )).body,
      );
      expect(
        (await grid(first))['model']['periods'].single['label'],
        'Primeira aula',
      );
      expect((await grid(first))['slots'].single['room'], 'Sala principal');
      expect((await grid(second))['slots'].single['room'], '');
      expect((await grid(second))['model'], isNull);
      final journals = jsonDecode(
        (await call(
          'GET',
          "classes/${second['id']}/journals",
          user: 'admin',
        )).body,
      ) as List;
      await post('schedule', {
        ...values,
        'journal': journals.single['id'],
        'weekday': 2,
        'room': 'Outra sala',
      });
      final conflict = await call(
        'POST',
        'schedule/apply',
        user: 'admin',
        data: {
          ...batch,
          'slots': [
            {...values, 'weekday': 2, 'start_minute': 460, 'end_minute': 510},
          ],
        },
      );
      expect(conflict.statusCode, 409, reason: conflict.body);
      expect((await grid(first))['slots'], hasLength(1));
      expect((await grid(second))['slots'], hasLength(2));
    },
  );

  test(
    'pastas: criação, conflito, mover, ciclo, excluir vazia e revisão',
    () async {
      final a = await create('Pasta A');
      final b = await create('Filha', parent: a['id']);
      final c = await create('Destino');
      expect(
        (await call('POST', 'folders', data: {'name': 'Pasta A'})).statusCode,
        409,
      );
      expect(
        (await call(
          'PATCH',
          'folders/${a['id']}',
          data: {'parent': b['id'], 'revision': 1},
        )).statusCode,
        409,
      );
      expect((await call('DELETE', 'folders/${a['id']}')).statusCode, 409);
      expect(
        (await call(
          'PATCH',
          'folders/${b['id']}',
          data: {'name': 'Movida', 'parent': c['id'], 'revision': 1},
        )).statusCode,
        200,
      );
      expect(
        (await call(
          'PATCH',
          'folders/${b['id']}',
          data: {'name': 'Obsoleta', 'revision': 1},
        )).statusCode,
        409,
      );
      expect((await call('DELETE', 'folders/${a['id']}')).statusCode, 200);
    },
  );
  test('isolamento, anexos autorizados e arquivo físico persistente', () async {
    final docs = jsonDecode((await call('GET', 'documents')).body) as List;
    final d = docs.first;
    final r = await call('GET', 'documents/${d['id']}/content');
    expect(r.statusCode, 200);
    expect(ascii.decode(r.bodyBytes.take(4).toList()), '%PDF');
    expect(
      (await call(
        'GET',
        'documents/${d['id']}/content',
        user: 'professor',
      )).statusCode,
      403,
    );
    expect(
      (await call(
        'GET',
        'documents/${d['id']}/content',
        user: 'secretaria',
      )).statusCode,
      200,
    );
    expect(
      (jsonDecode(
        (await call('GET', 'documents', user: 'secretaria')).body,
      ) as List).every((v) => v['uploader'] == 'admin'),
      true,
    );
    expect(
      (await call(
        'PATCH',
        'documents/${d['id']}',
        user: 'secretaria',
        data: {'revision': 1, 'name': 'Inválido'},
      )).statusCode,
      403,
    );
    expect((await call('DELETE', 'documents/${d['id']}')).statusCode, 409);
    expect(await File('${store.files.path}/${d['storage']}').exists(), true);
    await server.close(force: true);
    await db.close();
    db = Database(File('${dir.path}/db.sqlite'));
    store = Store(db, store.files);
    await store.seed(test: true);
    server = await io.serve(buildHandler(store), '127.0.0.1', 0);
    base = 'http://127.0.0.1:${server.port}/api/v1';
    final documents = jsonDecode((await call('GET', 'documents')).body) as List;
    expect(documents.map((row) => row['name']), [
      'Requerimento demonstrativo.pdf',
    ]);
    expect(
      (await call('GET', 'documents/${d['id']}/content')).bodyBytes,
      r.bodyBytes,
    );
  });
  test('upload multipart transfere bytes e rejeita arquivo inválido', () async {
    final f = await create('Importação');
    final original = (await call('GET', 'documents')).body;
    final d = (jsonDecode(original) as List).first;
    final bytes = (await call('GET', 'documents/${d['id']}/content')).bodyBytes;
    Future<http.Response> upload(List<int> b) async {
      final r =
          http.MultipartRequest(
              'POST',
              Uri.parse('$base/documents').replace(
                queryParameters: {
                  'name': 'Importado.pdf',
                  'folder': f['id'],
                  'type': 'Histórico',
                },
              ),
            )
            ..headers['Authorization'] = 'Bearer ${tokens['aluno']}'
            ..files.add(
              http.MultipartFile.fromBytes('file', b, filename: 'original.pdf'),
            );
      return http.Response.fromStream(await r.send());
    }

    final r = await upload(bytes);
    expect(r.statusCode, 201);
    final saved = jsonDecode(r.body);
    expect(
      (await call('GET', 'documents/${saved['id']}/content')).bodyBytes,
      bytes,
    );
    expect((await upload([1, 2, 3])).statusCode, 400);
    expect(
      store.files.listSync().where((f) => f.path.endsWith('.part')),
      isEmpty,
    );
  });
  test('solicitação completa, idempotência, histórico e transições', () async {
    final data = {
      'operation': 'envio-1',
      'service': 'declaracao',
      'subject': 'Declaração teste',
      'description': 'Informações fictícias.',
    };
    final created = await call('POST', 'requests', data: data);
    expect(created.statusCode, 201);
    final id = jsonDecode(created.body)['id'];
    expect(
      jsonDecode((await call('POST', 'requests', data: data)).body)['id'],
      id,
    );
    Future<http.Response> action(
      String action,
      int revision, {
      String user = 'secretaria',
    }) => call(
      'POST',
      'requests/$id/actions',
      user: user,
      data: {
        'action': action,
        'revision': revision,
        'text': 'Resposta fictícia',
      },
    );
    expect((await action('complete', 1)).statusCode, 409);
    expect((await action('start', 1, user: 'professor')).statusCode, 403);
    expect((await action('start', 1)).statusCode, 200);
    expect((await action('ask', 2)).statusCode, 200);
    expect((await action('complement', 3, user: 'aluno')).statusCode, 200);
    expect((await action('complete', 4)).statusCode, 200);
    final detail = jsonDecode((await call('GET', 'requests/$id')).body);
    expect(detail['state'], 'Concluída');
    expect((detail['events'] as List).length, 5);
    expect((await action('start', 5)).statusCode, 409);
  });
  test('grêmio, encaminhamento e permissão por setor', () async {
    final r = await call(
      'POST',
      'requests',
      user: 'gremio',
      data: {
        'operation': 'atividade-1',
        'service': 'atividade',
        'subject': 'Feira',
        'description': 'Uso do auditório',
      },
    );
    expect(r.statusCode, 201);
    final id = jsonDecode(r.body)['id'];
    expect(
      (await call('GET', 'requests/$id', user: 'secretaria')).statusCode,
      403,
    );
    expect(
      (await call(
        'POST',
        'requests/$id/actions',
        user: 'coordenacao',
        data: {
          'action': 'forward',
          'revision': 1,
          'department': 'secretaria',
          'text': 'Preparar autorização',
        },
      )).statusCode,
      200,
    );
    expect(
      (await call('GET', 'requests/$id', user: 'coordenacao')).statusCode,
      403,
    );
    expect(
      (await call('GET', 'requests/$id', user: 'secretaria')).statusCode,
      200,
    );
  });
  test('template de aluno, dados inválidos, saúde e reset explícito', () async {
    expect(
      (await http.get(Uri.parse('${base.split('/api/').first}/health')))
          .statusCode,
      200,
    );
    expect(
      (await call('POST', 'folders', data: {'name': ' '})).statusCode,
      400,
    );
    final model = jsonDecode(
      await File('../../assets/templates/pasta-escolar.json').readAsString(),
    ) as Map<String, dynamic>;
    final template = jsonDecode(
      (await call('POST', 'templates', user: 'secretaria', data: model)).body,
    );
    final course = jsonDecode(
      (await call(
        'POST',
        'courses',
        user: 'secretaria',
        data: {
          'name': 'Curso do teste',
          'modality': 'Regular',
          'template': template['id'],
        },
      )).body,
    );
    final group = jsonDecode(
      (await call(
        'POST',
        'classes',
        user: 'secretaria',
        data: {
          'course': course['id'],
          'name': 'Turma do teste',
          'school_year': 2026,
          'period_label': 'Anual',
          'grade': 'Etapa',
          'shift': 'Matutino',
          'capacity': 40,
        },
      )).body,
    );
    final registered = await call(
      'POST',
      'students',
      user: 'secretaria',
      data: {'name': 'Pessoa do teste', 'class_group': group['id']},
    );
    expect(registered.statusCode, 201, reason: registered.body);
    final list = jsonDecode(
      (await call('GET', 'students', user: 'secretaria')).body,
    ) as List;
    final detail = jsonDecode(
      (await call(
        'GET',
        'students/${list.single['id']}',
        user: 'secretaria',
      )).body,
    );
    expect(
      (detail['requirements'] as List).any(
        (r) => r['type'] == 'Carteira de vacinação',
      ),
      true,
    );
    expect(
      (await call(
        'POST',
        'reset',
        data: {'confirmation': 'RESTAURAR'},
      )).statusCode,
      403,
    );
    expect(
      (await call('POST', 'reset', user: 'admin', data: {})).statusCode,
      400,
    );
    final parentA = await create('Raiz A');
    final parentB = await create('Raiz B');
    await create('Mesmo nome', parent: parentA['id']);
    await create('Mesmo nome', parent: parentB['id']);
    expect(
      (await call(
        'POST',
        'reset',
        user: 'admin',
        data: {'confirmation': 'RESTAURAR'},
      )).statusCode,
      200,
    );
    await issueSessions();
    final documents = jsonDecode((await call('GET', 'documents')).body) as List;
    expect(
      documents.map((row) => row['name']),
      containsAll([
        'Requerimento demonstrativo.pdf',
        'Comprovante de matrícula.pdf',
      ]),
    );
  });
  test('conferência de anexo exige atendente e revisão atual', () async {
    final d = (jsonDecode((await call('GET', 'documents')).body) as List).first;
    expect(
      (await call(
        'POST',
        'documents/${d['id']}/review',
        data: {'revision': 1, 'status': 'Conferido'},
      )).statusCode,
      403,
    );
    expect(
      (await call(
        'POST',
        'documents/${d['id']}/review',
        user: 'secretaria',
        data: {
          'revision': 1,
          'status': 'Precisa de correção',
          'note': 'Imagem ilegível',
        },
      )).statusCode,
      200,
    );
    expect(
      (await call(
        'POST',
        'documents/${d['id']}/review',
        user: 'secretaria',
        data: {'revision': 1, 'status': 'Conferido'},
      )).statusCode,
      409,
    );
    expect(
      (await call('GET', 'documents/${d['id']}', user: 'professor')).statusCode,
      403,
    );
  });
}
