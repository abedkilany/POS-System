import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/manufacturing.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawId = 'audit-mfg-durability-raw';
const _outputId = 'audit-mfg-durability-output';

Future<ManufacturingOrder> _start(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(id: _rawId, code: 'AUD-MFG-RAW', stock: 0, cost: 3),
  );
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(id: _outputId, code: 'AUD-MFG-FG', stock: 0, cost: 0),
  );
  final raw = await store.inventory.createWarehouse(name: 'Audit raw materials');
  final finished = await store.inventory.createWarehouse(name: 'Audit output');
  await store.inventory.adjustStock(
    productId: _rawId,
    warehouseId: raw.id,
    quantityDelta: 12,
    reason: 'Manufacturing durability fixture',
  );
  final bom = await store.inventory.createBillOfMaterials(
    name: 'Audit production recipe',
    outputProductId: _outputId,
    outputQuantity: 2,
    components: const [
      BillOfMaterialsLine(productId: _rawId, productName: 'Raw item', quantity: 3),
    ],
  );
  return store.inventory.startManufacturingOrder(
    bomId: bom.id,
    quantity: 4,
    rawMaterialsWarehouseId: raw.id,
    finishedGoodsWarehouseId: finished.id,
  );
}

Future<ManufacturingOrder> _finish(AppStore store, String orderId) =>
    store.inventory.finishManufacturingOrder(
      orderId: orderId,
      actualQuantity: 4,
    );

Future<List<QueryRow>> _completionEvents(String orderId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, entity_type, entity_id, operation, payload_json
      FROM sync_events
      WHERE (entity_type = 'manufacturing_order' AND entity_id = ?
             AND operation = 'complete')
         OR (entity_type = 'inventory_batch' AND entity_id IN (
           SELECT id FROM inventory_batches WHERE source_id = ?
             AND source_type = 'manufacturing_output'
         ))
      ORDER BY entity_type, id
      ''',
      variables: <Variable<Object>>[
        Variable<String>(orderId),
        Variable<String>(orderId),
      ],
    ).get();

Future<({
  ManufacturingOrder order,
  List<QueryRow> movements,
  List<QueryRow> batches,
  List<QueryRow> journal,
  List<QueryRow> stockEvents,
})> _readState(String orderId) async {
  final db = SqliteMigrationManager.database!;
  final order = (await BusinessSqliteStore.readManufacturingOrders(db))
      .singleWhere((order) => order.id == orderId);
  final variables = <Variable<Object>>[Variable<String>(orderId)];
  final movements = await db.customSelect(
    '''
    SELECT id, movement_type, quantity, unit_cost, batch_id
    FROM stock_movements WHERE movement_group_id = ? AND deleted_at = ''
    ORDER BY movement_type, id
    ''',
    variables: variables,
  ).get();
  final stockEvents = await db.customSelect(
    '''
    SELECT e.entity_id FROM sync_events e
    JOIN stock_movements m ON m.id = e.entity_id
    WHERE e.entity_type = 'stock_movement' AND m.movement_group_id = ?
    ORDER BY e.entity_id
    ''',
    variables: variables,
  ).get();
  final batches = await db.customSelect(
    '''
    SELECT b.id, bb.product_id, bb.quantity, b.unit_cost, bb.warehouse_id
    FROM inventory_batch_balances bb
    JOIN inventory_batches b ON b.id = bb.batch_id
    WHERE bb.store_id = ? AND bb.product_id IN (?, ?)
    ORDER BY bb.product_id, bb.batch_id
    ''',
    variables: <Variable<Object>>[
      Variable<String>(order.storeId),
      const Variable<String>(_rawId),
      const Variable<String>(_outputId),
    ],
  ).get();
  final journal = await db.customSelect(
    '''
    SELECT je.id, je.reference_no, jl.account_id, jl.debit, jl.credit, jl.currency
    FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_type = 'manufacturing_order'
      AND je.reference_id = ? AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: variables,
  ).get();
  return (
    order: order,
    movements: movements,
    batches: batches,
    journal: journal,
    stockEvents: stockEvents,
  );
}

Future<({ManufacturingOrder order, String batchId})> _expectCompleted(
  AppStore store,
  String orderId,
) async {
  final state = await _readState(orderId);
  final order = state.order;
  expect(order.status, 'completed');
  expect(order.actualOutputQuantity, 4);
  expect(order.totalMaterialCost, 18);
  expect(order.actualUnitCost, 4.5);

  expect(state.batches, hasLength(2));
  final outputBatch = state.batches.singleWhere(
    (row) => row.read<String>('product_id') == _outputId,
  );
  final rawBatch = state.batches.singleWhere(
    (row) => row.read<String>('product_id') == _rawId,
  );
  final outputBatchId = outputBatch.read<String>('id');
  expect(
    (rawBatch.read<double>('quantity'), rawBatch.read<double>('unit_cost')),
    (6.0, 3.0),
  );
  expect(
    (outputBatch.read<double>('quantity'), outputBatch.read<double>('unit_cost')),
    (4.0, 4.5),
  );
  expect(rawBatch.read<String>('warehouse_id'), order.rawMaterialsWarehouseId);
  expect(outputBatch.read<String>('warehouse_id'), order.finishedGoodsWarehouseId);
  expect(await store.inventory.totalStockFromSqlite(_rawId), 6);
  expect(await store.inventory.totalStockFromSqlite(_outputId), 4);
  expect(
    state.movements.map((row) => (
          row.read<String>('movement_type'),
          row.read<double>('quantity'),
          row.read<double>('unit_cost'),
          row.read<String>('batch_id'),
        )),
    [
      ('manufacturing_consume', -6.0, 3.0, rawBatch.read<String>('id')),
      ('manufacturing_produce', 4.0, 4.5, outputBatchId),
    ],
  );
  expect(
    state.stockEvents.map((row) => row.read<String>('entity_id')).toSet(),
    state.movements.map((row) => row.read<String>('id')).toSet(),
  );

  final raw = await AccountingService.resolveAccountRole('inventory_raw');
  final wip = await AccountingService.resolveAccountRole('inventory_wip');
  final finished = await AccountingService.resolveAccountRole('inventory_finished');
  expect(order.journalEntryId, isNotEmpty);
  expect(state.journal.map((row) => row.read<String>('id')).toSet(),
      {order.journalEntryId});
  expect(state.journal.map((row) => row.read<String>('reference_no')).toSet(),
      {order.orderNo});
  expect(
    state.journal.map((row) => (
          row.read<String>('account_id'),
          row.read<double>('debit'),
          row.read<double>('credit'),
          row.read<String>('currency'),
        )),
    unorderedEquals([
      (raw, 0.0, 18.0, 'USD'),
      (wip, 18.0, 0.0, 'USD'),
      (wip, 0.0, 18.0, 'USD'),
      (finished, 18.0, 0.0, 'USD'),
    ]),
  );
  return (order: order, batchId: outputBatchId);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('manufacturing completion durably records the order and produced batch events',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final started = await _start(store);
    expect(await _completionEvents(started.id), isEmpty);

    await _finish(store, started.id);
    final persisted = await _expectCompleted(store, started.id);
    // Read SQLite immediately after the operation reports success, before any
    // unrelated save can flush events still held only by AppStore.
    final events = await _completionEvents(started.id);
    expect(events.map((row) => (
          row.read<String>('entity_type'),
          row.read<String>('entity_id'),
          row.read<String>('operation'),
        )), [
      ('inventory_batch', persisted.batchId, 'upsert'),
      ('manufacturing_order', started.id, 'complete'),
    ]);
    final order = jsonDecode(events.last.read<String>('payload_json')) as Map;
    final batch = jsonDecode(events.first.read<String>('payload_json')) as Map;
    expect(
      (
        order['status'],
        order['actualOutputQuantity'],
        order['totalMaterialCost'],
        order['journalEntryId'],
      ),
      ('completed', 4, 18, persisted.order.journalEntryId),
    );
    expect(
      (batch['sourceId'], batch['initialQuantity'], batch['unitCost']),
      (started.id, 4, 4.5),
    );
  });

  test(
    'a manufacturing journal write failure restores the open order and permits retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final started = await _start(store);
      final before = await _readState(started.id);
      expect(before.movements, isEmpty);
      expect(before.journal, isEmpty);
      expect(await store.inventory.totalStockFromSqlite(_rawId), 12);
      expect(await store.inventory.totalStockFromSqlite(_outputId), 0);

      await db.customStatement('''
        CREATE TEMP TRIGGER audit_manufacturing_journal_failure
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'manufacturing_order'
        BEGIN SELECT RAISE(ABORT, 'audit manufacturing journal write failure'); END
        ''');
      try {
        await expectLater(
          _finish(store, started.id),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('audit manufacturing journal write failure'))),
        );
      } finally {
        await db.customStatement('DROP TRIGGER audit_manufacturing_journal_failure');
      }
      final failed = await _readState(started.id);
      expect(failed.order.toJson(), before.order.toJson());
      expect(failed.movements, isEmpty);
      expect(failed.journal, isEmpty);
      expect(failed.stockEvents, isEmpty);
      expect(await _completionEvents(started.id), isEmpty);
      expect(failed.batches.map((row) => row.data),
          before.batches.map((row) => row.data));
      expect(await store.inventory.totalStockFromSqlite(_rawId), 12);
      expect(await store.inventory.totalStockFromSqlite(_outputId), 0);

      final retry = await _finish(store, started.id);
      final persisted = await _expectCompleted(store, started.id);
      expect(retry.journalEntryId, persisted.order.journalEntryId);
      final replay = await _finish(store, started.id);
      expect(replay.journalEntryId, persisted.order.journalEntryId);
      await _expectCompleted(store, started.id);
    },
  );
}
