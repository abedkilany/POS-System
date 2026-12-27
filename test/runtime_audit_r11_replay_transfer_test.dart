import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('R11 INV-003 same costing method replay preserves durable history and settings', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    // The SQLite test fixture permits a transition; return to the only
    // supported production method before checking its replay.
    await store.inventory.setInventoryCostingMethod(InventoryCostingMethod.fifo,
        reason: 'R11 fixture transition');
    await store.inventory.setInventoryCostingMethod(InventoryCostingMethod.batch,
        reason: 'R11 establish supported costing method');
    await LocalDatabaseService.flushPendingWrites();

    Future<Map<String, Object?>> snapshot() async {
      final history = await BusinessSqliteStore.readCostingMethodHistory(db);
      final rows = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      final mirror = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'inventory_costing_method_v1'",
      ).getSingle();
      final events = await db.customSelect(
        'SELECT id FROM sync_events ORDER BY id',
      ).get();
      return {
        'history': history.map((entry) => jsonEncode(entry.toJson())).toList(),
        'setting': rows.read<String>('value'),
        'mirror': mirror.read<String>('value'),
        'events': events.map((row) => row.read<String>('id')).toList(),
      };
    }

    final before = await snapshot();
    expect(before['setting'], InventoryCostingMethod.batch.code);
    expect(before['mirror'], before['setting']);
    expect(before['history'], isNotEmpty);
    expect(store.catalog.costingMethodHistory.where((entry) => entry.effectiveTo == null),
        hasLength(1));
    final runtimeHistory = store.catalog.costingMethodHistory
        .map((entry) => jsonEncode(entry.toJson())).toList();

    await store.inventory.setInventoryCostingMethod(InventoryCostingMethod.batch,
        reason: 'R11 replay same intent');
    await LocalDatabaseService.flushPendingWrites();

    expect(await snapshot(), before);
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    expect(store.catalog.costingMethodHistory
        .map((entry) => jsonEncode(entry.toJson())).toList(), runtimeHistory);
  });

  test('R11 PUR-005 sequential same purchase receipt replay leaves one posting', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const productId = 'audit-r11-receipt-replay-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId, code: 'AUD-R11-RECEIPT', stock: 0, price: 17, cost: 6,
    ));
    final draft = await store.commerce.createPurchase(
      supplierId: 'audit-r11-receipt-supplier',
      supplierName: 'R11 receipt supplier',
      items: const <PurchaseItem>[
        PurchaseItem(productId: productId, productName: 'R11 receipt product', quantity: 2, unitCost: 6),
      ],
      receiveNow: false, paymentStatus: 'credit', paymentMethod: 'Credit',
    );
    Future<List<Map<String, Object?>>> readRows(String query) async =>
        (await db.customSelect(query, variables: <Variable<Object>>[
          Variable<String>(draft.id),
        ]).get()).map((row) => Map<String, Object?>.from(row.data)).toList();

    Future<Map<String, Object?>> snapshot() async => {
      'purchase': await readRows("SELECT * FROM purchases WHERE id = ?"),
      'journal': await readRows("SELECT * FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = '' ORDER BY id"),
      'stock_moves': await readRows("SELECT * FROM stock_movements WHERE movement_type = 'purchase_receive' AND reference_id = ? AND deleted_at = '' ORDER BY id"),
      'supplier_ledger': await readRows("SELECT * FROM account_transactions WHERE reference_id = ? ORDER BY id"),
      'receipt_events': await readRows("SELECT * FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'receive' ORDER BY id"),
      'runtime_receipt_events': store.sync.changes.where((change) =>
          change.entityType == 'purchase' && change.entityId == draft.id &&
          change.operation == 'receive').map((change) => change.toJson()).toList(),
      'stock': await store.inventory.totalStockFromSqlite(productId),
    };

    await store.commerce.receivePurchase(draft.id);
    await LocalDatabaseService.flushPendingWrites();
    final first = await snapshot();
    final persisted = await store.commerce.reloadPurchaseFromSqlite(draft.id);
    expect(persisted!.status, 'Received');
    expect(first['journal'], hasLength(1));
    expect(first['stock_moves'], hasLength(1));
    expect(first['supplier_ledger'], isNotEmpty);
    expect(first['runtime_receipt_events'], hasLength(1));
    expect(first['stock'], 2);

    await store.commerce.receivePurchase(draft.id);
    await LocalDatabaseService.flushPendingWrites();
    expect(await snapshot(), first);
    expect((await store.commerce.reloadPurchaseFromSqlite(draft.id))!.status, 'Received');
  });

  test('R11 INV-019 single-line transfer edit reverses each original movement exactly once', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const productId = 'audit-r11-transfer-reversal-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId, code: 'AUD-R11-TRANSFER', stock: 0, cost: 4,
    ));
    final source = await store.inventory.createWarehouse(name: 'R11 source', code: 'R11-TS');
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final destination = await store.inventory.createWarehouse(name: 'R11 destination', code: 'R11-TD');
    await store.inventory.adjustStock(productId: productId, warehouseId: source.id,
        quantityDelta: 12, reason: 'R11 reversal fixture');

    final order = await store.inventory.createWarehouseTransferOrder(
      fromWarehouseId: source.id, toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(productId: productId, productName: 'R11 product', quantity: 3),
      ],
    );
    Future<List<Map<String, Object?>>> movements() async =>
        (await db.customSelect(
          "SELECT id, warehouse_id, quantity, movement_group_id, reversal_of_movement_id FROM stock_movements WHERE reference_id = ? AND deleted_at = '' ORDER BY id",
          variables: <Variable<Object>>[Variable<String>(order.id)],
        ).get()).map((row) => Map<String, Object?>.from(row.data)).toList();

    final original = await movements();
    expect(original, isNotEmpty);
    expect(original.every((row) => row['reversal_of_movement_id'] == ''), isTrue);
    expect(await support.sqliteWarehouseQuantity(productId: productId, warehouseId: source.id, storeId: store.runtime.identity.storeId), 9);
    expect(await support.sqliteWarehouseQuantity(productId: productId, warehouseId: destination.id, storeId: store.runtime.identity.storeId), 3);

    final edited = await store.inventory.editWarehouseTransferOrder(
      orderId: order.id, expectedVersion: order.version,
      fromWarehouseId: source.id, toWarehouseId: destination.id,
      items: const <WarehouseTransferOrderItem>[
        WarehouseTransferOrderItem(productId: productId, productName: 'R11 product', quantity: 5),
      ],
      notes: 'R11 corrected transfer quantity',
    );
    final result = await movements();
    expect(edited.version, order.version + 1);
    expect(edited.totalUnits, 5);
    for (final row in original) {
      expect(result.where((item) => item['id'] == row['id']).single, row);
      final reverse = result.where((item) => item['reversal_of_movement_id'] == row['id']).single;
      expect(reverse['warehouse_id'], row['warehouse_id']);
      expect((reverse['quantity'] as num).toDouble(), -(row['quantity'] as num).toDouble());
      expect(reverse['movement_group_id'], '${order.id}:transfer_edit:v${edited.version}:reverse');
    }
    expect(await support.sqliteWarehouseQuantity(productId: productId, warehouseId: source.id, storeId: store.runtime.identity.storeId), 7);
    expect(await support.sqliteWarehouseQuantity(productId: productId, warehouseId: destination.id, storeId: store.runtime.identity.storeId), 5);
  });
}
