import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/customer.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('SYS-002 selected restore changes customers only and selected preimage restores prior state without reversing inventory', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const id = 'r15-selected-customer';
    Future<void> customer(String name) => store.commerce.addOrUpdateCustomer(
        Customer(id: id, name: name, phone: '', address: ''));
    const product = 'r15-selected-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: product, code: 'R15-SELECTED', stock: 0, cost: 3));
    final warehouse = await store.inventory.createWarehouse(name: 'R15 selected', code: 'R15-SEL');
    await store.inventory.adjustStock(productId: product, warehouseId: warehouse.id,
      quantityDelta: 2, reason: 'archive stock');
    await customer('Archived customer');
    final archive = await store.recovery.exportBackupJson();
    final plan = store.recovery.inspectBackupJson(archive);
    expect(plan.sections.singleWhere((section) => section.id == 'stockMovements').warning,
        contains('inventory batches'));
    await customer('Current customer');
    await store.inventory.adjustStock(productId: product, warehouseId: warehouse.id,
      quantityDelta: 3, reason: 'current stock after archive');
    final preimage = await store.recovery.exportBackupJson();
    final identity = store.runtime.identity;
    Future<Map<String, List<Map<String, Object?>>>> inventory() async {
      final result = <String, List<Map<String, Object?>>>{};
      for (final table in ['products', 'warehouse_inventory', 'inventory_batches',
        'inventory_batch_balances', 'stock_movements', 'stock_operations',
        'journal_entries', 'journal_lines']) {
        result[table] = (await db.customSelect('SELECT * FROM $table').get())
            .map((row) => row.data).toList();
      }
      return result;
    }
    final before = await inventory();
    Future<String> durableName() async => (await BusinessSqliteStore.readCustomers(db))
        .singleWhere((item) => item.id == id).name;
    await store.recovery.importBackupJson(archive, selectedSectionIds: {'customers'});
    expect(await durableName(), 'Archived customer');
    expect(store.commerce.customers.singleWhere((item) => item.id == id).name, 'Archived customer');
    expect(await inventory(), before);
    expect(store.runtime.identity.toJson(), identity.toJson());

    await store.recovery.importBackupJson(preimage, selectedSectionIds: {'customers'});
    expect(await durableName(), 'Current customer');
    expect(store.commerce.customers.singleWhere((item) => item.id == id).name, 'Current customer');
    expect(await inventory(), before);
    expect(await store.inventory.totalStockFromSqlite(product), 5);
    final events = await db.customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'").get();
    expect(events, hasLength(2));
  });
}
