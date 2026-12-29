import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  test('MFG-001 and MFG-005 same create intent returns durable row once, distinct intent creates another', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'r15-raw', code: 'R15-RAW', stock: 0, cost: 2));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'r15-fg', code: 'R15-FG', stock: 0, cost: 0));
    final raw = await store.inventory.createWarehouse(name: 'R15 raw', code: 'R15-RAW');
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final fg = await store.inventory.createWarehouse(name: 'R15 finished', code: 'R15-FG');
    Future<BillOfMaterials> recipe(String request, {double quantity = 2}) =>
      store.inventory.createBillOfMaterials(
        requestId: request, name: 'R15 recipe', outputProductId: 'r15-fg',
        outputQuantity: 1, components: [
          BillOfMaterialsLine(productId: 'r15-raw', productName: 'Raw', quantity: quantity),
        ]);
    await db.customStatement("""
      CREATE TEMP TRIGGER r15_bom_fail BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'bill_of_materials'
      BEGIN SELECT RAISE(ABORT, 'r15 bom outbox fault'); END
    """);
    try {
      await expectLater(recipe('bom-one'), throwsA(predicate<Object>(
        (error) => error.toString().contains('r15 bom outbox fault'))));
      expect((await BusinessSqliteStore.readBillOfMaterials(db))
          .where((item) => item.name == 'R15 recipe'), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER r15_bom_fail');
    }
    final pair = await Future.wait([recipe('bom-one'), recipe('bom-one')]);
    expect(pair.first.id, pair.last.id);
    await expectLater(recipe('bom-one', quantity: 3), throwsStateError);
    final other = await recipe('bom-two');
    expect(other.id, isNot(pair.first.id));
    final persisted = (await BusinessSqliteStore.readBillOfMaterials(db))
        .where((item) => item.name == 'R15 recipe');
    expect(persisted.map((item) => item.id), unorderedEquals([pair.first.id, other.id]));
    Future<ManufacturingOrder> start(String request, {double quantity = 1}) =>
      store.inventory.startManufacturingOrder(
        requestId: request, bomId: pair.first.id, quantity: quantity,
        rawMaterialsWarehouseId: raw.id, finishedGoodsWarehouseId: fg.id);
    await db.customStatement("""
      CREATE TEMP TRIGGER r15_order_fail BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'manufacturing_order'
      BEGIN SELECT RAISE(ABORT, 'r15 order outbox fault'); END
    """);
    try {
      await expectLater(start('order-one'), throwsA(predicate<Object>(
        (error) => error.toString().contains('r15 order outbox fault'))));
      expect((await BusinessSqliteStore.readManufacturingOrders(db))
          .where((item) => item.bomId == pair.first.id), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER r15_order_fail');
    }
    final orders = await Future.wait([start('order-one'), start('order-one')]);
    expect(orders.first.id, orders.last.id);
    await expectLater(start('order-one', quantity: 2), throwsStateError);
    final second = await start('order-two');
    expect(second.id, isNot(orders.first.id));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect((await recipe('bom-one')).id, pair.first.id);
    expect((await start('order-one')).id, orders.first.id);
    expect((await BusinessSqliteStore.readManufacturingOrders(db))
        .where((item) => item.bomId == pair.first.id).map((item) => item.id),
        unorderedEquals([orders.first.id, second.id]));
    for (final entity in ['bill_of_materials', 'manufacturing_order']) {
      final events = (await db.customSelect(
        "SELECT entity_id FROM sync_events WHERE entity_type = '$entity' AND operation = 'create'",
      ).get()).map((row) => row.data['entity_id']);
      final expected = entity == 'bill_of_materials'
          ? [pair.first.id, other.id] : [orders.first.id, second.id];
      expect(events.where(expected.contains), unorderedEquals(expected));
    }
  });

  test('INV-006 same waste intent posts quantity and journal once, independent intent posts again', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const product = 'r15-waste';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: product, code: 'R15-WASTE', stock: 0, cost: 5));
    final warehouse = await store.inventory.createWarehouse(name: 'R15 waste', code: 'R15-W');
    await store.inventory.adjustStock(productId: product, warehouseId: warehouse.id,
      quantityDelta: 10, reason: 'R15 seed');
    Future<void> waste(String request, {double quantity = 2}) =>
      store.inventory.recordWasteLoss(requestId: request, productId: product,
        warehouseId: warehouse.id, quantity: quantity, reason: 'damaged');
    Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await db.customSelect(sql).get()).map((row) => row.data).toList();
    await db.customStatement("""
      CREATE TEMP TRIGGER r15_waste_fail BEFORE INSERT ON settings
      WHEN NEW.key LIKE 'create_intent_v1_%'
      BEGIN SELECT RAISE(ABORT, 'r15 receipt fault'); END
    """);
    try {
      await expectLater(waste('waste-one'), throwsA(predicate<Object>(
        (error) => error.toString().contains('r15 receipt fault'))));
      expect(await store.inventory.totalStockFromSqlite(product), 10);
      expect(await rows("SELECT id FROM journal_entries WHERE reference_type = 'inventory_waste'"), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER r15_waste_fail');
    }
    await Future.wait([waste('waste-one'), waste('waste-one')]);
    expect(await store.inventory.totalStockFromSqlite(product), 8);
    final movements = await rows("SELECT * FROM stock_movements WHERE product_id = 'r15-waste' AND movement_type = 'waste'");
    final journals = await rows("SELECT * FROM journal_entries WHERE reference_type = 'inventory_waste'");
    final events = await rows("SELECT * FROM sync_events WHERE entity_type = 'stock_movement'");
    expect(movements, isNotEmpty);
    expect(journals, hasLength(1));
    await store.runtime.reloadAllAfterDatabaseChange();
    await waste('waste-one');
    await expectLater(waste('waste-one', quantity: 3), throwsStateError);
    expect(await rows("SELECT * FROM stock_movements WHERE product_id = 'r15-waste' AND movement_type = 'waste'"), movements);
    expect(await rows("SELECT * FROM journal_entries WHERE reference_type = 'inventory_waste'"), journals);
    expect(await rows("SELECT * FROM sync_events WHERE entity_type = 'stock_movement'"), events);
    await waste('waste-two');
    expect(await store.inventory.totalStockFromSqlite(product), 6);
    expect(await rows("SELECT id FROM journal_entries WHERE reference_type = 'inventory_waste'"), hasLength(2));
  });
}
