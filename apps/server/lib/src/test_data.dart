import 'maintenance.dart';
import 'store.dart';

Future<void> loadTestData(Store store) async {
  const actor = {'id': 'server', 'name': 'Servidor', 'role': 'admin'};
  final maintenance = Maintenance(store);
  final loaded = await store.db.rows(
    "SELECT 1 FROM courses UNION ALL SELECT 1 FROM audit_events WHERE action='load_sample' LIMIT 1",
  );
  if (loaded.isEmpty) {
    await maintenance.restoreBundled(actor, initial: true);
  } else if ((await store.db.rows("""
    SELECT id FROM users WHERE id='admin' AND role='admin'
    AND NOT EXISTS(SELECT 1 FROM credentials)
  """)).isNotEmpty) {
    await maintenance.provisionBundledAccounts(actor);
  }
}
