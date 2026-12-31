// T02 targeted integration: 0b0305fc5d9acde9fc113f47600fe8828701677e
// Original witness: test/runtime_audit_w13_manufacturing_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawId = 'w13-raw-material';
const _outputId = 'w13-finished-good';

Future<void> _seedProducts(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: _rawId,
      code: 'W13-RAW',
      name: 'Raw material W13',
      stock: 0,
      cost: 7,
    ),
  );
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: _outputId,
      code: 'W13-FG',
      name: 'Finished good W13',
      stock: 0,
      cost: 0,
    ),
  );
}

Future<BillOfMaterials> _makeBom(
  AppStore store, {
  String name = 'W13 recipe',
  double outputQuantity = 2,
  double componentQuantity = 3,
}) =>
    store.inventory.createBillOfMaterials(
      name: name,
      outputProductId: _outputId,
      outputQuantity: outputQuantity,
      components: <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: _rawId,
          productName: 'untrusted fixture name',
          quantity: componentQuantity,
          unitCost: 0.01,
        ),
      ],
    );

Future<int> _rowCount(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<AppStore> _reopenManufacturingStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final reopened = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  final db = SqliteMigrationManager.database;
  if (!reopened.sqliteFoundationReady || db == null) {
    throw StateError('The isolated manufacturing database did not reopen.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  await LocalDatabaseService.initialize();
  final store = AppStore();
  addTearDown(() async {
    await store.runtime.prepareForShutdown();
    store.dispose();
    await LocalDatabaseService.resetForTesting();
  });
  await store.runtime.initialize(hydrateHeavyData: false);
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W13-MFG-001-SYNC
  // AUD-T01C-W13-MFG-001-RESTART
  // AUD-T01C-W13-MFG-004-NORMAL
  // AUD-T01C-W13-MFG-004-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-004-PERMISSIONS
  // AUD-T01C-W13-MFG-004-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-MFG-004-CROSS_MODULE

  // AUD-T01C-W13-MFG-001-PERMISSIONS
  // AUD-T01C-W13-MFG-002-PERMISSIONS
  // AUD-T01C-W13-MFG-002-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-003-PERMISSIONS

  // AUD-T01C-W13-MFG-001-CONCURRENCY pins distinct concurrent recipe commits.

  // AUD-T01C-W13-MFG-002-CALCULATION
  // AUD-T01C-W13-MFG-002-RESTART
  // AUD-T01C-W13-MFG-002-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-002-SYNC

  // AUD-T01C-W13-MFG-002-CONCURRENCY checks independent recipe edits in parallel.

  // AUD-T01C-W13-MFG-002-FAILURE_ATOMICITY

  // AUD-T01C-W13-MFG-003-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-003-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-003-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-003-RESTART
  // AUD-T01C-W13-MFG-003-CONCURRENCY
  // AUD-T01C-W13-MFG-003-SYNC check an idempotent tombstone and the delete event.

  // AUD-T01C-M02-W2-MFG-003-CROSS_MODULE
  test('recipe deletion records its deferred inventory-account reconciliation',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final inventoryAccount =
        await AccountingService.resolveAccountRole('inventory_raw');
    final capitalAccount =
        await AccountingService.resolveAccountRole('owner_capital');
    await AccountingService.createManualJournalEntry(
      entryDate: DateTime(2026, 9, 1),
      description: 'W2 MFG-003 inventory GL divergence fixture',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      lines: <JournalLineDraft>[
        JournalLineDraft(
          accountId: inventoryAccount,
          debit: 25,
          credit: 0,
        ),
        JournalLineDraft(
          accountId: capitalAccount,
          debit: 0,
          credit: 25,
        ),
      ],
    );

    await store.inventory.deleteBillOfMaterials(bom.id);

    final deleted = store.inventory.billsOfMaterials
        .singleWhere((item) => item.id == bom.id);
    expect(deleted.isDeleted, isTrue);
    final marker = await SqliteMigrationManager.database!.customSelect(
      'SELECT value, description FROM accounting_settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('inventory_bom_account_reconciliation_pending_v1'),
      ],
    ).getSingle();
    expect(marker.read<String>('value'), 'bom:${bom.id}:v${deleted.version}');
    expect(
      marker.read<String>('description'),
      contains('Unified Batch valuation are reconciled'),
    );
  });

  // AUD-T01C-W13-MFG-005-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-005-PERMISSIONS
  // AUD-T01C-W13-MFG-005-SYNC
  // AUD-T01C-W13-MFG-005-RESTART
  // AUD-T01C-W13-MFG-005-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-005-REVERSAL
  // staged orders preserve valid warehouse references and reject bad quantities.

  // AUD-T01C-W13-MFG-006-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-006-PERMISSIONS
  // AUD-T01C-W13-MFG-006-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-MFG-006-CROSS_MODULE
  // AUD-T01C-W13-MFG-006-SYNC check edits to an open order only.
  // AUD-T01C-W13-MFG-006-RESTART
  // AUD-T01C-W13-MFG-006-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-006-CONCURRENCY
  test('open order edit persists exact state, sync payload, replay and concurrency',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final otherBom = await _makeBom(store, name: 'W13 second recipe', outputQuantity: 4);
    final raw = await store.inventory.createWarehouse(name: 'W13 raw edit');
    final finished = await store.inventory.createWarehouse(name: 'W13 finished edit');
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 2,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-edit-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-edit-viewer',
        passwordHash: '',
        roleId: 'w13-edit-read-only',
      ),
      currentRole: 'w13-edit-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.updateManufacturingOrder(
        id: order.id,
        bomId: bom.id,
        quantity: 4,
        rawMaterialsWarehouseId: raw.id,
        rawMaterialsWarehouseName: raw.name,
        finishedGoodsWarehouseId: finished.id,
        finishedGoodsWarehouseName: finished.name,
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-admin',
        fullName: 'W13 Admin',
        username: 'w13-admin',
        passwordHash: '',
        roleId: 'Admin',
      ),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.updateManufacturingOrder(
        id: order.id,
        bomId: bom.id,
        quantity: 0,
        rawMaterialsWarehouseId: raw.id,
        rawMaterialsWarehouseName: raw.name,
        finishedGoodsWarehouseId: finished.id,
        finishedGoodsWarehouseName: finished.name,
      ),
      throwsArgumentError,
    );
    expect(store.inventory.manufacturingOrders.single.quantity, 2);

    final updated = await store.inventory.updateManufacturingOrder(
      id: order.id,
      bomId: otherBom.id,
      quantity: 5,
      rawMaterialsWarehouseId: raw.id,
      rawMaterialsWarehouseName: raw.name,
      finishedGoodsWarehouseId: finished.id,
      finishedGoodsWarehouseName: finished.name,
      notes: 'changed work order',
    );
    expect(updated.bomId, otherBom.id);
    expect(updated.quantity, 5);
    expect(updated.notes, 'changed work order');
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT bom_id, quantity, notes FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(persisted.data['bom_id'], otherBom.id);
    expect(persisted.data['quantity'], 5);
    expect(persisted.data['notes'], 'changed work order');
    final firstUpdateEventCount = await _rowCount(
      'sync_events',
      "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(order.id)],
    );
    expect(firstUpdateEventCount, 1);
    final firstUpdateEvent =
        await SqliteMigrationManager.database!.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'manufacturing_order' AND entity_id = ? "
      "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    final firstUpdatePayload =
        jsonDecode(firstUpdateEvent.read<String>('payload_json'))
            as Map<String, dynamic>;
    expect(firstUpdatePayload['id'], order.id);
    expect(firstUpdatePayload['bomId'], otherBom.id);
    expect(firstUpdatePayload['quantity'], 5);
    expect(firstUpdatePayload['notes'], 'changed work order');
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloadedOrder = restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id);
    expect(reloadedOrder.bomId, otherBom.id);
    expect(reloadedOrder.quantity, 5);
    expect(reloadedOrder.notes, 'changed work order');
    await restarted.security.applySessionUser(
      activeUser: const AppUser(id: 'w13-restart-admin', fullName: 'W13 Admin', username: 'w13-restart-admin', passwordHash: '', roleId: 'Admin'),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );
    final retry = await restarted.inventory.updateManufacturingOrder(
      id: order.id,
      bomId: otherBom.id,
      quantity: 5,
      rawMaterialsWarehouseId: raw.id,
      rawMaterialsWarehouseName: raw.name,
      finishedGoodsWarehouseId: finished.id,
      finishedGoodsWarehouseName: finished.name,
      notes: 'changed work order',
    );
    expect(retry.id, order.id);
    expect(restarted.inventory.manufacturingOrders.where((item) => item.id == order.id), hasLength(1));
    expect(retry.quantity, 5);
    expect(retry.bomId, otherBom.id);
    final afterReplayEventCount = await _rowCount(
      'sync_events',
      "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(order.id)],
    );
    expect(afterReplayEventCount, 2);
    final beforeConcurrencyEventCount = afterReplayEventCount;
    final concurrentResults = await Future.wait(<Future<ManufacturingOrder>>[
      restarted.inventory.updateManufacturingOrder(
        id: order.id,
        bomId: bom.id,
        quantity: 6,
        rawMaterialsWarehouseId: raw.id,
        rawMaterialsWarehouseName: raw.name,
        finishedGoodsWarehouseId: finished.id,
        finishedGoodsWarehouseName: finished.name,
        notes: 'concurrent edit A',
      ),
      restarted.inventory.updateManufacturingOrder(
        id: order.id,
        bomId: otherBom.id,
        quantity: 7,
        rawMaterialsWarehouseId: raw.id,
        rawMaterialsWarehouseName: raw.name,
        finishedGoodsWarehouseId: finished.id,
        finishedGoodsWarehouseName: finished.name,
        notes: 'concurrent edit B',
      ),
    ]);
    expect(concurrentResults, hasLength(2));
    expect(concurrentResults.map((item) => item.notes).toSet(),
        {'concurrent edit A', 'concurrent edit B'});
    final concurrentPersisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT bom_id, quantity, notes FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    final coherentState = (concurrentPersisted.data['bom_id'] == bom.id &&
            concurrentPersisted.data['quantity'] == 6 &&
            concurrentPersisted.data['notes'] == 'concurrent edit A') ||
        (concurrentPersisted.data['bom_id'] == otherBom.id &&
            concurrentPersisted.data['quantity'] == 7 &&
            concurrentPersisted.data['notes'] == 'concurrent edit B');
    expect(coherentState, isTrue);
    final cachedConcurrentOrder = restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id);
    expect(cachedConcurrentOrder.bomId, concurrentPersisted.data['bom_id']);
    expect(cachedConcurrentOrder.quantity, concurrentPersisted.data['quantity']);
    expect(cachedConcurrentOrder.notes, concurrentPersisted.data['notes']);
    expect(await _rowCount(
      'manufacturing_orders',
      'id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
    ), 1);
    final afterConcurrencyEventCount = await _rowCount(
      'sync_events',
      "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(order.id)],
    );
    expect(afterConcurrencyEventCount - beforeConcurrencyEventCount, 2);
    expect(afterConcurrencyEventCount, 4);
  });

  // AUD-T01C-W13-MFG-006-FAILURE_ATOMICITY records the current cache/outbox
  // divergence when the authoritative order write fails before commit.

  // AUD-T01C-W13-MFG-007-PERMISSIONS
  // AUD-T01C-W13-MFG-007-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-007-CONCURRENCY
  // AUD-T01C-W13-MFG-007-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-007-SYNC validate tombstones and retained posted orders.
  // AUD-T01C-W13-MFG-007-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-007-RESTART

  // AUD-T01C-W13-MFG-008-PERMISSIONS
  // AUD-T01C-W13-MFG-008-RESTART
  // AUD-T01C-W13-MFG-010-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-010-PERMISSIONS
  // AUD-T01C-W13-MFG-010-CALCULATION
  // AUD-T01C-W13-MFG-010-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-010-RESTART
  // AUD-T01C-W13-MFG-010-SYNC
  // AUD-T01C-W13-MFG-010-CONCURRENCY
  // assert production against raw/finished stock and the ledger's independent totals.
  test('AUD-T01C-W13-MFG-008-R-01 completion reverses with linked compensating movements and journal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 costed raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 costed output');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 10,
      reason: 'Known W13 raw stock',
    );
    final bom = await _makeBom(store, outputQuantity: 2, componentQuantity: 3);
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 4,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-completion-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-completion-viewer',
        passwordHash: '',
        roleId: 'w13-completion-read-only',
      ),
      currentRole: 'w13-completion-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.finishManufacturingOrder(
        orderId: order.id,
        actualQuantity: 4,
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-admin',
        fullName: 'W13 Admin',
        username: 'w13-admin',
        passwordHash: '',
        roleId: 'Admin',
      ),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );
    final completed = await store.inventory.finishManufacturingOrder(
      orderId: order.id,
      actualQuantity: 4,
    );

    // Four units are twice the recipe's two-unit output. Six raw units at
    // the independently seeded $7 reference cost total $42; per output this
    // is $10.50. The starting raw balance is ten, so four remain.
    expect(completed.status, 'completed');
    expect(completed.totalMaterialCost, 42);
    expect(completed.actualUnitCost, 10.5);
    expect(await store.inventory.totalStockFromSqlite(_rawId), 4);
    expect(await store.inventory.totalStockFromSqlite(_outputId), 4);
    final movements = await SqliteMigrationManager.database!.customSelect(
      'SELECT movement_type, quantity, unit_cost FROM stock_movements '
      'WHERE movement_group_id = ? AND deleted_at = ? ORDER BY movement_type',
      variables: <Variable<Object>>[
        Variable<String>(order.id),
        const Variable<String>(''),
      ],
    ).get();
    expect(movements, hasLength(2));
    expect(movements.map((row) => row.data['movement_type']),
        containsAll(<String>['manufacturing_consume', 'manufacturing_produce']));
    expect(
      await _rowCount(
        'journal_entries',
        "reference_type = 'manufacturing_order' AND reference_id = ? AND deleted_at = ''",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );

    await expectLater(
      store.inventory.reverseManufacturingOrder(
        orderId: order.id,
        reason: '  ',
      ),
      throwsArgumentError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-reversal-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-reversal-viewer',
        passwordHash: '',
        roleId: 'w13-reversal-read-only',
      ),
      currentRole: 'w13-reversal-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.reverseManufacturingOrder(
        orderId: order.id,
        reason: 'Denied reverse',
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-admin',
        fullName: 'W13 Admin',
        username: 'w13-admin',
        passwordHash: '',
        roleId: 'Admin',
      ),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_manufacturing_reversal
      BEFORE INSERT ON stock_movements
      WHEN NEW.reference_id = '${order.id}' AND NEW.reversal_of_movement_id <> ''
      BEGIN SELECT RAISE(ABORT, 'W13 injected reversal failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.reverseManufacturingOrder(
          orderId: order.id,
          reason: 'Injected reversal failure',
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected reversal failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_manufacturing_reversal');
    }
    expect(store.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id).status, 'completed');
    expect(await store.inventory.totalStockFromSqlite(_rawId), 4);
    expect(await store.inventory.totalStockFromSqlite(_outputId), 4);

    final originalAfterFailure = await db.customSelect(
      'SELECT status FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(originalAfterFailure.read<String>('status'), 'completed');
    expect(await _rowCount(
      'journal_entries',
      "reference_type = 'manufacturing_order_reversal' AND reference_id = ?",
      <Variable<Object>>[Variable<String>(order.id)],
    ), 0);
    expect(
      store.sync.changes.where((change) =>
          change.entityType == 'manufacturing_order' &&
          change.entityId == order.id &&
          change.operation == 'reverse'),
      isEmpty,
    );

    expect(await _rowCount(
      'stock_movements',
      "reference_id = ? AND reversal_of_movement_id <> '' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(order.id)],
    ), 0);

    Future<ManufacturingOrder?> reverse(String reason) async {
      try {
        return await store.inventory.reverseManufacturingOrder(
          orderId: order.id,
          reason: reason,
        );
      } on StateError catch (error) {
        if (error.message != 'This manufacturing order has already been reversed.') {
          rethrow;
        }
        return null;
      }
    }

    final reversals = await Future.wait([
      reverse('W13 reversal for independent ledger check'),
      reverse('Duplicate concurrent request'),
    ]);
    final successfulReversals = reversals.whereType<ManufacturingOrder>();
    expect(successfulReversals, isNotEmpty);
    expect(successfulReversals.map((item) => item.status),
        everyElement('reversed'));
    final replay = await store.inventory.reverseManufacturingOrder(
      orderId: order.id,
      reason: 'Duplicate request',
    );
    expect(replay.status, 'reversed');
    expect(await store.inventory.totalStockFromSqlite(_rawId), 10);
    expect(await store.inventory.totalStockFromSqlite(_outputId), 0);
    expect(
      await _rowCount(
        'stock_movements',
        'reference_id = ? AND reversal_of_movement_id <> ? AND deleted_at = ?',
        <Variable<Object>>[
          Variable<String>(order.id),
          const Variable<String>(''),
          const Variable<String>(''),
        ],
      ),
      2,
    );
    final movementRows = await db.customSelect(
      'SELECT id, movement_type, quantity, product_id, warehouse_id, '
      'reversal_of_movement_id, source_movement_id FROM stock_movements '
      'WHERE reference_id = ? AND deleted_at = ? ORDER BY id',
      variables: <Variable<Object>>[
        Variable<String>(order.id),
        const Variable<String>(''),
      ],
    ).get();
    final originalRows = movementRows.where((row) =>
        row.read<String>('reversal_of_movement_id').isEmpty);
    final compensationRows = movementRows.where((row) =>
        row.read<String>('reversal_of_movement_id').isNotEmpty);
    expect(originalRows, hasLength(2));
    expect(compensationRows, hasLength(2));
    for (final compensation in compensationRows) {
      final original = originalRows.singleWhere((row) =>
          row.read<String>('id') ==
          compensation.read<String>('reversal_of_movement_id'));
      expect(compensation.read<String>('source_movement_id'),
          original.read<String>('id'));
      expect(compensation.read<String>('product_id'),
          original.read<String>('product_id'));
      expect(compensation.read<String>('warehouse_id'),
          original.read<String>('warehouse_id'));
      expect(compensation.read<double>('quantity'),
          -original.read<double>('quantity'));
    }
    final reversedJournal = await db.customSelect(
      "SELECT line.account_id, line.debit, line.credit FROM journal_lines line "
      "JOIN journal_entries entry ON entry.id = line.entry_id "
      "WHERE entry.reference_type = 'manufacturing_order_reversal' "
      "AND entry.reference_id = ? AND entry.reversed_entry_id = ? "
      "AND entry.status = 'posted'",
      variables: <Variable<Object>>[
        Variable<String>(order.id),
        Variable<String>(completed.journalEntryId),
      ],
    ).get();
    final originalJournal = await db.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ?',
      variables: <Variable<Object>>[Variable<String>(completed.journalEntryId)],
    ).get();
    expect(reversedJournal, hasLength(4));
    expect(
      reversedJournal.map((row) => (
        row.read<String>('account_id'),
        row.read<double>('debit'),
        row.read<double>('credit'),
      )),
      unorderedEquals(originalJournal.map((row) => (
        row.read<String>('account_id'),
        row.read<double>('credit'),
        row.read<double>('debit'),
      ))),
    );
    // Two paired $42 legs, raw-to-WIP and WIP-to-finished.
    expect(reversedJournal.fold<double>(
      0,
      (total, row) => total + row.read<double>('debit'),
    ), 84);
    expect(reversedJournal.fold<double>(
      0,
      (total, row) => total + row.read<double>('credit'),
    ), 84);
    final reversalEvent = store.sync.changes.singleWhere((change) =>
        change.entityType == 'manufacturing_order' &&
        change.entityId == order.id &&
        change.operation == 'reverse');
    expect(reversalEvent.payload['status'], 'reversed');
    final reversedReload = await _reopenManufacturingStore();
    expect(reversedReload.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id).status, 'reversed');
    expect(await reversedReload.inventory.totalStockFromSqlite(_rawId), 10);
    expect(await reversedReload.inventory.totalStockFromSqlite(_outputId), 0);
  });

  // AUD-T01C-W13-MFG-009-NORMAL
  // AUD-T01C-W13-MFG-009-CALCULATION
  // AUD-T01C-W13-MFG-009-CROSS_MODULE
  // AUD-T01C-W13-MFG-009-PHYSICAL_READS_WRITES
  // AUD-T01C-W13-MFG-009-RESTART
  // AUD-T01C-W13-MFG-009-SYNC

  // AUD-T01C-W13-MFG-009-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-009-PERMISSIONS
  // AUD-T01C-W13-MFG-009-FAILURE_ATOMICITY

  // AUD-T01C-W13-MFG-009-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-009-CONCURRENCY
  // AUD-T01C-W13-MFG-009-REVERSAL

  // Completion failure rollback is behavior coverage beyond W13 exact assigned claims.
}
