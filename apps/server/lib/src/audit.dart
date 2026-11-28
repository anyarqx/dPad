import 'dart:io';

import 'store.dart';

class Audit {
  final Store store;
  const Audit(this.store);

  static const insert = 'INSERT INTO audit_events VALUES(?,?,?,?,?,?,?)';
  static List<Object?> entry(
    Map user,
    String action,
    String resource, [
    String? target,
  ]) => [uuid.v4(), user['id'], user['name'], action, resource, target, now()];

  Future<void> write(
    Map user,
    String action,
    String resource, [
    String? target,
  ]) async {
    try {
      await store.db.exec(insert, entry(user, action, resource, target));
    } catch (_) {
      stderr.writeln('Não foi possível registrar uma operação na auditoria.');
    }
  }

  Future<void> capture(
    Map user,
    String method,
    List<String> path,
    String? resultId,
  ) async {
    if (path.length < 3 || path[0] != 'api' || path[1] != 'v1') return;
    final resource = path[2];
    final target = path.length > 3 ? path[3] : resultId;
    final command = path.length > 4 ? path[4] : null;
    if (resource == 'maintenance' && target == 'backups') {
      if (method == 'POST' && path.length == 4)
        await write(user, 'create', 'backups', resultId);
      if (method == 'GET' && path.last == 'content')
        await write(user, 'download', 'backups', command);
      return;
    }
    if (method == 'GET') {
      if ((resource == 'documents' && command == 'content') ||
          (resource == 'students' && command == 'report.pdf'))
        await write(user, 'download', resource, target);
      return;
    }
    if (!const {
          'academic',
          'accounts',
          'assessments',
          'auth',
          'bulk',
          'classes',
          'components',
          'courses',
          'documents',
          'enrollments',
          'folders',
          'institution',
          'journals',
          'justifications',
          'lessons',
          'period-models',
          'requests',
          'schedule',
          'students',
          'subjects',
          'teachers',
          'templates',
        }.contains(resource) ||
        (resource == 'schedule' && target == 'check') ||
        command == 'pdf')
      return;
    final action = switch (method) {
      'POST' => command ?? (path.length == 3 ? 'create' : target),
      'PATCH' => 'update',
      'DELETE' => 'delete',
      _ => null,
    };
    if (action != null) await write(user, action, resource, resultId ?? target);
  }

  Future<Map<String, dynamic>> page(Map user, String? offset) async {
    if (!store.admin(user))
      throw ApiError(403, 'A auditoria exige administração.');
    final start = int.tryParse(offset ?? '0');
    if (start == null || start < 0) throw ApiError(400, 'Página inválida.');
    const limit = 50;
    final rows = await store.db.rows(
      'SELECT * FROM audit_events ORDER BY created DESC,id DESC LIMIT ? OFFSET ?',
      [limit + 1, start],
    );
    return {'items': rows.take(limit).toList(), 'more': rows.length > limit};
  }
}
