import 'maintenance.dart';
import 'store.dart';

Future<void> loadTestData(Store store) async {
  if ((await store.db.rows(
    "SELECT 1 FROM courses UNION ALL SELECT 1 FROM audit_events WHERE action='load_sample' LIMIT 1",
  )).isNotEmpty)
    return;
  final admin = await store.one('users', 'admin');
  await Maintenance(store).restoreBundled(admin, initial: true);
}
