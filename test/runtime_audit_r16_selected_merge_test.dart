import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/customer.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('SYS-003 explicit selected customer merge preserves local newer records, adds missing records and survives reload', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await store.commerce.addOrUpdateCustomer(Customer(id: 'r16-local',
      name: 'Local wins', phone: '', address: ''));
    await store.commerce.addOrUpdateCustomer(Customer(id: 'r16-update',
      name: 'Old local', phone: '', address: ''));
    final backup = jsonDecode(await store.recovery.exportBackupJson()) as Map<String, dynamic>;
    final future = DateTime.now().add(const Duration(minutes: 1));
    final past = DateTime.utc(2020);
    backup['customers'] = [
      Customer(id: 'r16-local', name: 'Stale backup', phone: '', address: '', updatedAt: past).toJson(),
      Customer(id: 'r16-update', name: 'Newer backup', phone: '', address: '', updatedAt: future).toJson(),
      Customer(id: 'r16-added', name: 'Added backup', phone: '', address: '', updatedAt: future).toJson(),
    ];
    final json = jsonEncode(backup);
    Future<Map<String, List<Map<String, Object?>>>> unrelated() async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in ['products', 'sales', 'warehouse_inventory', 'stock_movements',
        'journal_entries', 'journal_lines', 'app_users']) {
        result[table] = (await db.customSelect('SELECT * FROM $table').get()).map((row) => row.data).toList();
      }
      return result;
    }
    final before = await unrelated();
    await expectLater(store.recovery.mergeBackupJson(json, selectedSectionIds: {'sales'}), throwsStateError);
    await store.recovery.mergeBackupJson(json, selectedSectionIds: {'customers'});
    Future<Map<String, String>> customers() async => {
      for (final c in await BusinessSqliteStore.readCustomers(db)) c.id: c.name};
    expect(await customers(), containsPair('r16-local', 'Local wins'));
    expect(await customers(), containsPair('r16-update', 'Newer backup'));
    expect(await customers(), containsPair('r16-added', 'Added backup'));
    expect(await unrelated(), before);
    final events = await db.customSelect("SELECT * FROM sync_events WHERE entity_type = 'customer' AND entity_id IN ('r16-update', 'r16-added')").get();
    await store.runtime.reloadAllAfterDatabaseChange();
    await store.recovery.mergeBackupJson(json, selectedSectionIds: {'customers'});
    expect((await db.customSelect("SELECT * FROM sync_events WHERE entity_type = 'customer' AND entity_id IN ('r16-update', 'r16-added')").get()).map((r) => r.data).toList(), events.map((r) => r.data).toList());
    expect(store.commerce.customers.singleWhere((c) => c.id == 'r16-added').name, 'Added backup');
    expect(await unrelated(), before);
  });
}
