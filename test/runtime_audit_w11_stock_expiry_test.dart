import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/core/services/unified_batch_phase4_closure_service.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _count(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<T> _afterSqliteRestart<T>(
  AppStore previous,
  Future<T> Function(AppStore reopened) verify,
) async {
  await previous.runtime.prepareForShutdown();
  await LocalDatabaseService.resetForTesting();
  await SqliteMigrationManager.initializeFreshSqlite();
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final reopened = AppStore();
  try {
    await reopened.runtime.initialize();
    await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
    return await verify(reopened);
  } finally {
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W11-INV004-REPLAY: concurrent same adjustment posts once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-replay-product',
        code: 'W11-REPLAY',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 replay warehouse',
      code: 'W11-RPL',
    );
    const operationId = 'AUD-T01C-W11-INV004-REPLAY';
    Future<void> adjust() => store.inventory.adjustStock(
          productId: 'w11-replay-product',
          warehouseId: warehouse.id,
          quantityDelta: 4,
          reason: 'opening count confirmed independently',
          operationReferenceId: operationId,
        );

    await Future.wait(<Future<void>>[adjust(), adjust()]);

    expect(await store.inventory.totalStockFromSqlite('w11-replay-product'), 4);
    expect(
      await _count(
        'stock_movements',
        'movement_group_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      1,
    );
    expect(
      await _count(
        'inventory_batches',
        'source_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      1,
    );
  });

  // Assigned case IDs: AUD-T01C-W11-INV-033-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-006-REVERSAL
  // Assigned case IDs: AUD-T01C-W11-INV-007-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-007-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-007-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-007-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-007-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-006-RESTART
// Assigned case IDs: AUD-T01C-W11-INV-007-RESTART
  test('AUD-T01C-W11-INV006-007-REVERSAL: waste reversal restores stock once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-waste-product',
        code: 'W11-WASTE',
        stock: 0,
        cost: 5,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 waste warehouse',
      code: 'W11-WST',
    );
    await store.inventory.adjustStock(
      productId: 'w11-waste-product',
      warehouseId: warehouse.id,
      quantityDelta: 7,
      reason: 'opening stock for disposal scenario',
      operationReferenceId: 'AUD-T01C-W11-INV006-OPEN',
    );
    await store.inventory.recordWasteLoss(
      productId: 'w11-waste-product',
      warehouseId: warehouse.id,
      quantity: 2,
      reason: 'two expired units',
      adjustmentCategory: 'expired',
    );
    final original = store.inventory.stockMovements.singleWhere(
      (movement) =>
          movement.productId == 'w11-waste-product' &&
          movement.type == 'waste',
    );
    expect(original.reason, 'two expired units');
    expect(original.adjustmentCategory, 'expired');
    expect(original.warehouseId, warehouse.id);

    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 5);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-waste-viewer',
        fullName: 'W11 Waste Viewer',
        username: 'w11-waste-viewer',
        passwordHash: '',
        roleId: 'w11-waste-viewer-role',
      ),
      currentRole: 'w11-waste-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.reverseWasteLossGroup(original.id),
      throwsStateError,
    );
    await expectLater(
      store.inventory.reverseWasteLossGroup('missing-waste-movement'),
      throwsArgumentError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 5);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-waste-manager',
        fullName: 'W11 Waste Manager',
        username: 'w11-waste-manager',
        passwordHash: '',
        roleId: 'w11-waste-manager-role',
        extraPermissions: <String>{AppPermission.inventoryWasteManage},
      ),
      currentRole: 'w11-waste-manager-role',
      permissions: const <String>{AppPermission.inventoryWasteManage},
      rememberLogin: false,
    );
    Future<bool> reverse() async {
      try {
        await store.inventory.reverseWasteLossGroup(original.id);
        return true;
      } on StateError {
        return false;
      }
    }

    final reverseResults = await Future.wait(<Future<bool>>[reverse(), reverse()]);
    expect(reverseResults.where((reversed) => reversed), hasLength(1));
    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 7);
    await expectLater(
      store.inventory.reverseWasteLossGroup(original.id),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-waste-product'), 7);
    final reversals = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT quantity, reversal_of_movement_id
      FROM stock_movements
      WHERE reversal_of_movement_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).get();
    expect(reversals, hasLength(1));
    expect(reversals.single.read<double>('quantity'), 2);
    expect(
      await _count(
        'sync_events',
        "entity_type = 'stock_movement' AND operation = 'reverse_waste'",
        const <Variable<Object>>[],
      ),
      1,
    );
    final reopenedStock = await _afterSqliteRestart(
      store,
      (reopened) async =>
          reopened.inventory.totalStockFromSqlite('w11-waste-product'),
    );
    expect(reopenedStock, 7);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-006-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-006-SYNC
  test('AUD-T01C-W11-INV006-WASTE-RACE: separate waste actions post independently',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-waste-race-product',
        code: 'W11-WASTE-RACE',
        stock: 0,
        cost: 3,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 waste race warehouse',
      code: 'W11-WR',
    );
    await store.inventory.adjustStock(
      productId: 'w11-waste-race-product',
      warehouseId: warehouse.id,
      quantityDelta: 7,
      reason: 'concurrent waste opening stock',
      operationReferenceId: 'AUD-T01C-W11-INV006-RACE-OPEN',
    );
    await Future.wait(<Future<void>>[
      store.inventory.recordWasteLoss(
        productId: 'w11-waste-race-product',
        warehouseId: warehouse.id,
        quantity: 1,
        reason: 'first independently recorded damage',
      ),
      store.inventory.recordWasteLoss(
        productId: 'w11-waste-race-product',
        warehouseId: warehouse.id,
        quantity: 1,
        reason: 'second independently recorded damage',
      ),
    ]);
    expect(await store.inventory.totalStockFromSqlite('w11-waste-race-product'), 5);
    expect(
      await _count(
        'stock_movements',
        "product_id = ? AND movement_type = 'waste' AND deleted_at = ''",
        const <Variable<Object>>[
          Variable<String>('w11-waste-race-product'),
        ],
      ),
      2,
    );
    final persistedEvents = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(DISTINCT e.entity_id) AS n
      FROM sync_events e
      JOIN stock_movements m ON m.id = e.entity_id
      WHERE e.entity_type = 'stock_movement'
        AND m.product_id = ? AND m.movement_type = 'waste'
        AND m.deleted_at = ''
      ''',
      variables: const <Variable<Object>>[
        Variable<String>('w11-waste-race-product'),
      ],
    ).getSingle();
    expect((persistedEvents.data['n'] as num).toInt(), 2);
  });

  test('AUD-T01C-W11-INV006-POLICY: waste rejects unauthorized and boundary inputs',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-policy-product',
        code: 'W11-POLICY',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 policy warehouse',
      code: 'W11-POL',
    );
    await store.inventory.adjustStock(
      productId: 'w11-policy-product',
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'policy fixture',
      operationReferenceId: 'AUD-T01C-W11-INV006-POLICY-OPEN',
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-viewer',
        fullName: 'W11 Viewer',
        username: 'w11-viewer',
        passwordHash: '',
        roleId: 'w11-viewer-role',
      ),
      currentRole: 'w11-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: 'w11-policy-product',
        warehouseId: warehouse.id,
        quantity: 1,
        reason: 'not authorized',
      ),
      throwsStateError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-manager',
        fullName: 'W11 Manager',
        username: 'w11-manager',
        passwordHash: '',
        roleId: 'w11-manager-role',
        extraPermissions: <String>{AppPermission.inventoryWasteManage},
      ),
      currentRole: 'w11-manager-role',
      permissions: const <String>{AppPermission.inventoryWasteManage},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.recordWasteLoss(
        productId: 'w11-policy-product',
        warehouseId: warehouse.id,
        quantity: 0,
        reason: 'zero boundary',
      ),
      throwsArgumentError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-policy-product'), 5);
    expect(
      await _count(
        'stock_movements',
        "product_id = ? AND movement_type = 'waste'",
        const <Variable<Object>>[Variable<String>('w11-policy-product')],
      ),
      0,
    );
  });

  // Assigned case IDs: AUD-T01C-W11-INV-008-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-008-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-008-REVERSAL
  // Assigned case IDs: AUD-T01C-W11-INV-008-CROSS_MODULE
// Assigned case IDs: AUD-T01C-W11-INV-008-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-008-FAILURE_ATOMICITY
// Assigned case IDs: AUD-T01C-W11-INV-008-SYNC
  // AUD-T01C-M02-W3-INV-009-X-01 / INV-009-REV-01 / INV-010-X-01
  // Assigned case IDs: AUD-T01C-W11-INV-010-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-INV-010-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-010-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-010-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-010-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-010-FAILURE_ATOMICITY
// Assigned case IDs: AUD-T01C-W11-INV-010-CALCULATION
// Assigned case IDs: AUD-T01C-W11-INV-008-CROSS_MODULE
// Assigned case IDs: AUD-T01C-W11-INV-008-RESTART
// Assigned case IDs: AUD-T01C-W11-INV-010-RESTART
  // AUD-T01C-M02-W3-INV008-REVERSAL
  test('AUD-T01C-W11-INV008-010-BATCH AUD-T01C-M02-W3-INV-010-FA-01: batch status and adjustment reversal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-batch-product',
        code: 'W11-BATCH',
        stock: 0,
        cost: 4,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 batch warehouse',
      code: 'W11-BAT',
    );
    const openingId = 'AUD-T01C-W11-INV008-OPEN';
    await store.inventory.adjustStock(
      productId: 'w11-batch-product',
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'batch status fixture',
      operationReferenceId: openingId,
    );
    final db = SqliteMigrationManager.database!;
    final batchRow = await db.customSelect(
      '''
      SELECT id, version FROM inventory_batches
      WHERE source_id = ? AND deleted_at = ''
      LIMIT 1
      ''',
      variables: const <Variable<Object>>[Variable<String>(openingId)],
    ).getSingle();
    final batchId = batchRow.read<String>('id');

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-viewer',
        fullName: 'W11 Batch Viewer',
        username: 'w11-batch-viewer',
        passwordHash: '',
        roleId: 'w11-batch-viewer-role',
      ),
      currentRole: 'w11-batch-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.setExpiryBatchStatus(batchId, 'blocked'),
      throwsStateError,
    );
    final unauthorizedStatus = await db.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(unauthorizedStatus.read<String>('status'), 'active');
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-manager',
        fullName: 'W11 Batch Manager',
        username: 'w11-batch-manager',
        passwordHash: '',
        roleId: 'w11-batch-manager-role',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'w11-batch-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );

    await store.inventory.setExpiryBatchStatus(batchId, 'blocked');
    final blocked = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(blocked.read<String>('status'), 'blocked');
    expect(blocked.read<int>('version'), batchRow.read<int>('version') + 1);
    final statusSyncEvent = await db.customSelect(
      '''
      SELECT operation, payload_json FROM sync_events
      WHERE entity_type = 'inventory_batch' AND entity_id = ?
      ORDER BY sequence DESC LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(statusSyncEvent.read<String>('operation'), 'status');
    expect(statusSyncEvent.read<String>('payload_json'), contains('blocked'));
    await store.inventory.setSaleWarehouseId(warehouse.id);
    await expectLater(
      store.commerce.createSale(
        customerName: 'W11 blocked batch sale',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'w11-batch-product',
            productName: 'W11 batch product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      ),
      throwsA(anything),
    );
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 5);
    expect(
      await _count(
        'stock_movements',
        "product_id = ? AND movement_type = 'sale' AND deleted_at = ''",
        const <Variable<Object>>[Variable<String>('w11-batch-product')],
      ),
      0,
    );
    await expectLater(
      store.inventory.setExpiryBatchStatus(batchId, 'expired'),
      throwsA(isA<Exception>()),
    );
    final afterInvalid = await db.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(afterInvalid.read<String>('status'), 'blocked');
    await store.inventory.setExpiryBatchStatus(batchId, 'active');

    await store.inventory.adjustExpiryBatchStock(
      productId: 'w11-batch-product',
      warehouseId: warehouse.id,
      batchId: batchId,
      quantityDelta: -2,
      reason: 'two units disposed from batch',
      adjustmentCategory: 'expired',
    );
    final original = (await store.inventory.stockMovements)
        .singleWhere((movement) =>
            movement.batchId == batchId && movement.quantity == -2);
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 3);
    final batchBalanceAfterAdjustment = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances '
      'WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(warehouse.id),
      ],
    ).getSingle();
    expect(batchBalanceAfterAdjustment.read<double>('quantity'), 3);
    expect(original.unitCost, 4);
    final adjustmentJournal = await db.customSelect(
      "SELECT id, status FROM journal_entries "
      "WHERE reference_type = 'inventory_waste' AND reference_id = ? "
      "AND deleted_at = '' AND status = 'posted'",
      variables: <Variable<Object>>[
        Variable<String>(original.movementGroupId),
      ],
    ).getSingle();
    final adjustmentJournalTotals = await db.customSelect(
      'SELECT SUM(debit) AS debit, SUM(credit) AS credit '
      'FROM journal_lines WHERE entry_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(adjustmentJournal.read<String>('id')),
      ],
    ).getSingle();
    expect(adjustmentJournalTotals.read<double>('debit'), 8);
    expect(adjustmentJournalTotals.read<double>('credit'), 8);
    final adjustmentJournalLines = await db.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines '
      'WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[
        Variable<String>(adjustmentJournal.read<String>('id')),
      ],
    ).get();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-reversal-viewer',
        fullName: 'W11 Batch Reversal Viewer',
        username: 'w11-batch-reversal-viewer',
        passwordHash: '',
        roleId: 'w11-batch-reversal-viewer-role',
      ),
      currentRole: 'w11-batch-reversal-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.reverseExpiryBatchAdjustment(original.id),
      throwsStateError,
    );
    await expectLater(
      store.inventory.reverseExpiryBatchAdjustment('missing-expiry-movement'),
      throwsArgumentError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 3);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-batch-reversal-manager',
        fullName: 'W11 Batch Reversal Manager',
        username: 'w11-batch-reversal-manager',
        passwordHash: '',
        roleId: 'w11-batch-reversal-manager-role',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'w11-batch-reversal-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );
    // Fail inside the reversal transaction after batch restoration starts but
    // before the accounting reversal is inserted. The failed commit must leave
    // the stock, original journal, movement history, cache, and sync queue at
    // their exact pre-attempt postimages.
    await db.customStatement('''
      CREATE TRIGGER w3_abort_expiry_reversal_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'inventory_waste_reversal'
      BEGIN
        SELECT RAISE(ABORT, 'injected expiry reversal journal failure');
      END;
    ''');
    try {
      await expectLater(
        store.inventory.reverseExpiryBatchAdjustment(original.id),
        throwsA(anything),
      );
      expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 3);
      final afterFailedReversal = await db.customSelect(
        'SELECT quantity FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(afterFailedReversal.read<double>('quantity'), 3);
      expect(
        store.inventory.stockMovements.any(
          (movement) => movement.id == 'reversal_${original.id}',
        ),
        isFalse,
      );
      expect(
        await _count(
          'stock_movements',
          'reversal_of_movement_id = ? AND deleted_at = ?',
          <Variable<Object>>[
            Variable<String>(original.id),
            const Variable<String>(''),
          ],
        ),
        0,
      );
      expect(
        await _count(
          'journal_entries',
          "reference_type = 'inventory_waste_reversal' AND reference_id = ? AND deleted_at = ''",
          <Variable<Object>>[Variable<String>(original.movementGroupId)],
        ),
        0,
      );
      expect(
        await _count(
          'sync_events',
          "entity_type = 'stock_movement' AND operation = 'reverse_expiry_batch'",
          const <Variable<Object>>[],
        ),
        0,
      );
    } finally {
      await db.customStatement(
        'DROP TRIGGER IF EXISTS w3_abort_expiry_reversal_journal',
      );
    }
    Future<bool> reverseExpiry() async {
      try {
        await store.inventory.reverseExpiryBatchAdjustment(original.id);
        return true;
      } on StateError {
        return false;
      }
    }

    final reversed = await Future.wait(<Future<bool>>[
      reverseExpiry(),
      reverseExpiry(),
    ]);
    expect(reversed.where((result) => result), hasLength(1));
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 5);
    final batchBalanceAfterReversal = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances '
      'WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(warehouse.id),
      ],
    ).getSingle();
    expect(batchBalanceAfterReversal.read<double>('quantity'), 5);
    await expectLater(
      store.inventory.reverseExpiryBatchAdjustment(original.id),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-batch-product'), 5);
    expect(
      await _count(
        'stock_movements',
        'reversal_of_movement_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          Variable<String>(original.id),
          const Variable<String>(''),
        ],
      ),
      1,
    );
    expect(
      await _count(
        'sync_events',
        "entity_type = 'stock_movement' AND operation = 'reverse_expiry_batch'",
        const <Variable<Object>>[],
      ),
      1,
    );
    final reversalMovement = await db.customSelect(
      '''
      SELECT product_id AS productId, warehouse_id AS warehouseId,
             batch_id AS batchId, quantity, reversal_of_movement_id AS sourceId
      FROM stock_movements
      WHERE reversal_of_movement_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).getSingle();
    expect(reversalMovement.read<String>('productId'), original.productId);
    expect(reversalMovement.read<String>('warehouseId'), warehouse.id);
    expect(reversalMovement.read<String>('batchId'), batchId);
    expect(reversalMovement.read<double>('quantity'), 2);
    expect(reversalMovement.read<String>('sourceId'), original.id);
    final journalReversal = await db.customSelect(
      "SELECT id, reversed_entry_id FROM journal_entries "
      "WHERE reference_type = 'inventory_waste_reversal' "
      'AND reference_id = ? AND deleted_at = ? AND status = ?',
      variables: <Variable<Object>>[
        Variable<String>(original.movementGroupId),
        const Variable<String>(''),
        const Variable<String>('posted'),
      ],
    ).getSingle();
    expect(
      journalReversal.read<String>('reversed_entry_id'),
      adjustmentJournal.read<String>('id'),
    );
    final journalReversalLines = await db.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines '
      'WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[
        Variable<String>(journalReversal.read<String>('id')),
      ],
    ).get();
    expect(journalReversalLines, hasLength(adjustmentJournalLines.length));
    expect(
      journalReversalLines.map((row) => (
        row.read<String>('account_id'),
        row.read<double>('debit'),
        row.read<double>('credit'),
      )),
      unorderedEquals(adjustmentJournalLines.map((row) => (
        row.read<String>('account_id'),
        row.read<double>('credit'),
        row.read<double>('debit'),
      ))),
    );
    final originalMovement = await db.customSelect(
      'SELECT quantity, deleted_at FROM stock_movements WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).getSingle();
    expect(originalMovement.read<double>('quantity'), -2);
    expect(originalMovement.read<String>('deleted_at'), '');
    final restartedBatchState = await _afterSqliteRestart(store, (reopened) async {
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT status FROM inventory_batches WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();
      return (
        await reopened.inventory.totalStockFromSqlite('w11-batch-product'),
        row.read<String>('status'),
      );
    });
    expect(restartedBatchState.$1, 5);
    expect(restartedBatchState.$2, 'active');
  });

// Assigned case IDs: AUD-T01C-W11-INV-001-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-001-FAILURE_ATOMICITY
// Assigned case IDs: AUD-T01C-W11-INV-001-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-001-RESTART
  // Assigned case IDs: AUD-T01C-W11-INV-008-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-008-REVERSAL
  test('AUD-T01C-W11-INV008-STATUS-RACE: concurrent batch status writes converge',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-status-race-product',
        code: 'W11-STATUS-RACE',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 status race warehouse',
      code: 'W11-STR',
    );
    await store.inventory.adjustStock(
      productId: 'w11-status-race-product',
      warehouseId: warehouse.id,
      quantityDelta: 2,
      reason: 'status race batch fixture',
      operationReferenceId: 'AUD-T01C-W11-INV008-STATUS-OPEN',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      "SELECT id, version FROM inventory_batches WHERE source_id = 'AUD-T01C-W11-INV008-STATUS-OPEN' AND deleted_at = '' LIMIT 1",
    ).getSingle();
    final batchId = batch.read<String>('id');
    final versionBefore = batch.read<int>('version');
    await Future.wait(<Future<void>>[
      store.inventory.setExpiryBatchStatus(batchId, 'blocked'),
      store.inventory.setExpiryBatchStatus(batchId, 'blocked'),
    ]);
    final blocked = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(blocked.read<String>('status'), 'blocked');
    expect(blocked.read<int>('version'), versionBefore + 2);
    expect(
      await _count(
        'sync_events',
        "entity_type = 'inventory_batch' AND entity_id = ? AND operation = 'status'",
        <Variable<Object>>[Variable<String>(batchId)],
      ),
      2,
    );
    await store.inventory.setExpiryBatchStatus(batchId, 'active');
    final restored = await db.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(restored.read<String>('status'), 'active');
  });

  test('AUD-T01C-W11-INV001-CREATE-RACE: duplicate warehouse creation is atomic',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final before = store.inventory.warehouses
        .where((warehouse) => warehouse.name == 'W11 concurrent unique')
        .length;
    expect(before, 0);
    final attempts = <Future<void>>[
      store.inventory
          .createWarehouse(name: 'W11 concurrent unique', code: 'W11-CU'),
      store.inventory
          .createWarehouse(name: 'W11 concurrent unique', code: 'W11-CU'),
    ];
    await expectLater(Future.wait(attempts), throwsArgumentError);

    final created = store.inventory.warehouses
        .where((warehouse) => warehouse.name == 'W11 concurrent unique')
        .toList();
    expect(created, hasLength(1));
    expect(created.single.id, isNotEmpty);
    expect(created.single.code, 'W11-CU');
    final syncEvent = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT operation FROM sync_events
      WHERE entity_type = 'warehouse' AND entity_id = ?
      ORDER BY sequence DESC LIMIT 1
      ''',
      variables: <Variable<Object>>[Variable<String>(created.single.id)],
    ).getSingle();
    expect(syncEvent.read<String>('operation'), 'create');
    await _afterSqliteRestart(store, (reopened) async {
      expect(
        reopened.inventory.warehouses
            .where((warehouse) => warehouse.id == created.single.id),
        hasLength(1),
      );
      return null;
    });
  });

// Assigned case IDs: AUD-T01C-W11-INV-004-RESTART
  // Assigned case IDs: AUD-T01C-W11-AUX-063-RESTART
  test('AUD-T01C-W11-INV004-RESTART: manual stock correction survives SQLite reopen',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-restart-adjustment-product',
        code: 'W11-RESTART-ADJ',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 restart adjustment warehouse',
      code: 'W11-RST',
    );
    await store.inventory.adjustStock(
      productId: 'w11-restart-adjustment-product',
      warehouseId: warehouse.id,
      quantityDelta: 6,
      reason: 'restart proof opening count',
      operationReferenceId: 'AUD-T01C-W11-INV004-RESTART',
    );
    final closedAtBeforeRestart = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
    ).getSingle();

    final reopenedState = await _afterSqliteRestart(store, (reopened) async {
      final movement = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT quantity, warehouse_id FROM stock_movements
        WHERE movement_group_id = ? AND deleted_at = ''
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('AUD-T01C-W11-INV004-RESTART'),
        ],
      ).getSingle();
      final closedAtAfterRestart = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
      ).getSingle();
      return (
        await reopened.inventory.totalStockFromSqlite(
          'w11-restart-adjustment-product',
        ),
        movement.read<double>('quantity'),
        movement.read<String>('warehouse_id'),
        closedAtAfterRestart.read<String>('value'),
      );
    });
    expect(reopenedState.$1, 6);
    expect(reopenedState.$2, 6);
    expect(reopenedState.$3, warehouse.id);
    expect(closedAtBeforeRestart.read<String>('value'), isNotEmpty);
    expect(reopenedState.$4, closedAtBeforeRestart.read<String>('value'));
  });

// Assigned case IDs: AUD-T01C-W11-INV-002-NORMAL
// Assigned case IDs: AUD-T01C-W11-INV-002-PHYSICAL_READS_WRITES
// Assigned case IDs: AUD-T01C-W11-INV-002-CROSS_MODULE
// Assigned case IDs: AUD-T01C-W11-INV-002-RETRY_IDEMPOTENCY
// Assigned case IDs: AUD-T01C-W11-INV-002-RESTART
  test('AUD-T01C-W11-INV002-SALE-WAREHOUSE: configured warehouse drives sale stock',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-sale-warehouse-product',
        code: 'W11-SALE-WH',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 configured sales warehouse',
      code: 'W11-SALE',
    );
    await store.inventory.adjustStock(
      productId: 'w11-sale-warehouse-product',
      warehouseId: warehouse.id,
      quantityDelta: 4,
      reason: 'sales-warehouse fixture',
      operationReferenceId: 'AUD-T01C-W11-INV002-OPEN',
    );
    await store.inventory.setSaleWarehouseId(warehouse.id);
    expect(store.inventory.saleWarehouseId, warehouse.id);
    await store.inventory.setSaleWarehouseId(warehouse.id);
    expect(store.inventory.saleWarehouseId, warehouse.id);

    final sale = await store.commerce.createSale(
      customerName: 'W11 sale warehouse customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: 'w11-sale-warehouse-product',
          productName: 'W11 sale warehouse product',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
    );
    expect(sale.warehouseId, warehouse.id);
    expect(
      await store.inventory.totalStockFromSqlite('w11-sale-warehouse-product'),
      3,
    );
    final saleMovement = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT warehouse_id, quantity
      FROM stock_movements
      WHERE reference_id = ? AND movement_type = 'sale' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(saleMovement.read<String>('warehouse_id'), warehouse.id);
    expect(saleMovement.read<double>('quantity'), -1);
    final persistedWarehouse = await _afterSqliteRestart(
      store,
      (reopened) async => reopened.inventory.saleWarehouseId,
    );
    expect(persistedWarehouse, warehouse.id);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-002-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-002-CONCURRENCY
  test('AUD-T01C-W11-INV002-BOUNDARY: unknown selection falls back to default warehouse',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-sale-fallback-product',
        code: 'W11-SALE-FALLBACK',
        stock: 0,
      ),
    );
    await store.inventory.adjustStock(
      productId: 'w11-sale-fallback-product',
      warehouseId: Warehouse.defaultId,
      quantityDelta: 2,
      reason: 'default warehouse sale fallback fixture',
      operationReferenceId: 'AUD-T01C-W11-INV002-FALLBACK-OPEN',
    );
    await Future.wait(<Future<void>>[
      store.inventory.setSaleWarehouseId('missing-sales-warehouse'),
      store.inventory.setSaleWarehouseId('missing-sales-warehouse'),
    ]);
    expect(store.inventory.saleWarehouseId, 'missing-sales-warehouse');
    final sale = await store.commerce.createSale(
      customerName: 'W11 fallback customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: 'w11-sale-fallback-product',
          productName: 'W11 fallback product',
          quantity: 1,
          unitPrice: 10,
        ),
      ],
    );
    expect(sale.warehouseId, Warehouse.defaultId);
    expect(
      await store.inventory.totalStockFromSqlite('w11-sale-fallback-product'),
      1,
    );
  });

  // Assigned case IDs: AUD-T01C-W11-INV-002-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-002-FAILURE_ATOMICITY
  test('AUD-T01C-W11-INV002-PERMISSION: sale warehouse setting requires settings access',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-settings-viewer',
        fullName: 'W11 Settings Viewer',
        username: 'w11-settings-viewer',
        passwordHash: '',
        roleId: 'w11-settings-viewer-role',
      ),
      currentRole: 'w11-settings-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    final before = store.inventory.saleWarehouseId;
    await expectLater(
      store.inventory.setSaleWarehouseId('unauthorized-warehouse'),
      throwsStateError,
    );
    expect(store.inventory.saleWarehouseId, before);
  });

// Assigned case IDs: AUD-T01C-W11-INV-003-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-003-RESTART
  test('AUD-T01C-W11-INV003-COSTING: concurrent costing transitions retain one head',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await Future.wait(<Future<void>>[
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'concurrent W11 first transition',
      ),
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'concurrent W11 repeated transition',
      ),
    ]);
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.fifo);
    expect(
      store.catalog.costingMethodHistory
          .where((entry) => entry.effectiveTo == null),
      hasLength(1),
    );
    expect(
      store.catalog.costingMethodHistory
          .singleWhere((entry) => entry.effectiveTo == null)
          .method,
      InventoryCostingMethod.fifo,
    );
    final reopenedMethod = await _afterSqliteRestart(
      store,
      (reopened) async => reopened.inventory.inventoryCostingMethod,
    );
    expect(reopenedMethod, InventoryCostingMethod.fifo);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-003-FAILURE_ATOMICITY
  test('AUD-T01C-W11-INV003-ATOMICITY: failed costing transition preserves method',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final beforeCount = store.catalog.costingMethodHistory.length;
    await db.customStatement('''
      CREATE TRIGGER w11_costing_history_abort
      BEFORE INSERT ON costing_method_history
      WHEN NEW.method = 'fifo'
      BEGIN
        SELECT RAISE(ABORT, 'injected costing history failure');
      END
    ''');
    await expectLater(
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'injected persistence failure',
      ),
      throwsA(anything),
    );
    await db.customStatement('DROP TRIGGER w11_costing_history_abort');
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    expect(store.catalog.costingMethodHistory.length, beforeCount);
    final fifoRows = await db.customSelect(
      "SELECT COUNT(*) AS n FROM costing_method_history WHERE method = 'fifo' AND deleted_at = ''",
    ).getSingle();
    expect((fifoRows.data['n'] as num).toInt(), 0);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-003-PERMISSIONS
  test('AUD-T01C-W11-INV003-PERMISSION: costing transition rejects unprivileged user',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final methodBefore = store.inventory.inventoryCostingMethod;
    final historyBefore = store.catalog.costingMethodHistory.length;
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-cost-viewer',
        fullName: 'W11 Cost Viewer',
        username: 'w11-cost-viewer',
        passwordHash: '',
        roleId: 'w11-cost-viewer-role',
      ),
      currentRole: 'w11-cost-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'must be denied',
      ),
      throwsStateError,
    );
    expect(store.inventory.inventoryCostingMethod, methodBefore);
    expect(store.catalog.costingMethodHistory.length, historyBefore);
  });

// Assigned case IDs: AUD-T01C-W11-INV-005-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-005-RETRY_IDEMPOTENCY
// Assigned case IDs: AUD-T01C-W11-INV-005-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-005-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-005-RESTART
  test('AUD-T01C-W11-INV005-EDIT: permission and version race protect adjustment',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'w11-edit-product';
    const operationId = 'AUD-T01C-W11-INV005-EDIT';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'W11-EDIT',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 edit warehouse',
      code: 'W11-EDIT',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'initial count fixture',
      operationReferenceId: operationId,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-adjust-viewer',
        fullName: 'W11 Adjustment Viewer',
        username: 'w11-adjust-viewer',
        passwordHash: '',
        roleId: 'w11-adjust-viewer-role',
      ),
      currentRole: 'w11-adjust-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: 1,
        quantityDelta: 2,
        reason: 'unprivileged edit',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 1);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-adjust-manager',
        fullName: 'W11 Adjustment Manager',
        username: 'w11-adjust-manager',
        passwordHash: '',
        roleId: 'w11-adjust-manager-role',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'w11-adjust-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );
    Future<bool> edit(double replacementQuantity) async {
      try {
        await store.inventory.editStockAdjustment(
          operationReferenceId: operationId,
          expectedVersion: 1,
          quantityDelta: replacementQuantity,
          reason: 'competing corrected count',
        );
        return true;
      } on StateError {
        return false;
      }
    }

    final winners = await Future.wait(<Future<bool>>[edit(2), edit(3)]);
    expect(winners.where((won) => won), hasLength(1));
    final stockAfterWinner = await store.inventory.totalStockFromSqlite(productId);
    expect(<double>{2, 3}, contains(stockAfterWinner));
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 2);
    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: 1,
        quantityDelta: 8,
        reason: 'replay with stale version',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), stockAfterWinner);
    expect(await store.inventory.manualStockAdjustmentVersion(operationId), 2);
    expect(
      await _count(
        'stock_movements',
        'movement_group_id = ? AND deleted_at = ?',
        <Variable<Object>>[
          const Variable<String>(operationId),
          const Variable<String>(''),
        ],
      ),
      3,
    );
    final syncedMovementCount = await SqliteMigrationManager.database!
        .customSelect(
      '''
      SELECT COUNT(DISTINCT e.entity_id) AS n
      FROM sync_events e
      JOIN stock_movements m ON m.id = e.entity_id
      WHERE e.entity_type = 'stock_movement'
        AND m.movement_group_id = ? AND m.deleted_at = ''
      ''',
      variables: const <Variable<Object>>[Variable<String>(operationId)],
    ).getSingle();
    expect((syncedMovementCount.data['n'] as num).toInt(), 3);
    final afterRestart = await _afterSqliteRestart(
      store,
      (reopened) async => (
        await reopened.inventory.totalStockFromSqlite(productId),
        await reopened.inventory.manualStockAdjustmentVersion(operationId),
      ),
    );
    expect(afterRestart.$1, stockAfterWinner);
    expect(afterRestart.$2, 2);
  });

// Assigned case IDs: AUD-T01C-W11-INV-009-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-009-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-009-FAILURE_ATOMICITY
// Assigned case IDs: AUD-T01C-W11-INV-009-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-009-RESTART
  test('AUD-T01C-W11-INV009-ADJUST-RACE: batch stock cannot be overdrawn concurrently',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-expiry-race-product',
        code: 'W11-EXP-RACE',
        stock: 0,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W11 expiry race warehouse',
      code: 'W11-EXR',
    );
    await store.inventory.adjustStock(
      productId: 'w11-expiry-race-product',
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'expiry race opening batch',
      operationReferenceId: 'AUD-T01C-W11-INV009-OPEN',
    );
    final batch = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id FROM inventory_batches
      WHERE source_id = 'AUD-T01C-W11-INV009-OPEN' AND deleted_at = ''
      LIMIT 1
      ''',
    ).getSingle();
    final batchId = batch.read<String>('id');
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-expiry-viewer',
        fullName: 'W11 Expiry Viewer',
        username: 'w11-expiry-viewer',
        passwordHash: '',
        roleId: 'w11-expiry-viewer-role',
      ),
      currentRole: 'w11-expiry-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.adjustExpiryBatchStock(
        productId: 'w11-expiry-race-product',
        warehouseId: warehouse.id,
        batchId: batchId,
        quantityDelta: -4,
        reason: 'denied expired disposal',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite('w11-expiry-race-product'), 5);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-expiry-manager',
        fullName: 'W11 Expiry Manager',
        username: 'w11-expiry-manager',
        passwordHash: '',
        roleId: 'w11-expiry-manager-role',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'w11-expiry-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );
    Future<bool> disposeFour() async {
      try {
        await store.inventory.adjustExpiryBatchStock(
          productId: 'w11-expiry-race-product',
          warehouseId: warehouse.id,
          batchId: batchId,
          quantityDelta: -4,
          reason: 'competing expired disposal',
          adjustmentCategory: 'expired',
        );
        return true;
      } on Object {
        return false;
      }
    }

    final results = await Future.wait(<Future<bool>>[disposeFour(), disposeFour()]);
    expect(results.where((succeeded) => succeeded), hasLength(1));
    expect(await store.inventory.totalStockFromSqlite('w11-expiry-race-product'), 1);
    expect(
      await _count(
        'stock_movements',
        "product_id = ? AND batch_id = ? AND movement_type = 'inventory_loss' AND deleted_at = ''",
        <Variable<Object>>[
          const Variable<String>('w11-expiry-race-product'),
          Variable<String>(batchId),
        ],
      ),
      1,
    );
    final syncEvents = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(DISTINCT e.entity_id) AS n
      FROM sync_events e
      JOIN stock_movements m ON m.id = e.entity_id
      WHERE e.entity_type = 'stock_movement'
        AND m.batch_id = ? AND m.movement_type = 'inventory_loss'
        AND m.deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect((syncEvents.data['n'] as num).toInt(), 1);
    final reopenedStock = await _afterSqliteRestart(
      store,
      (reopened) async =>
          reopened.inventory.totalStockFromSqlite('w11-expiry-race-product'),
    );
    expect(reopenedStock, 1);
  });

  test(
    'AUD-T01C-M02-W3-INV-009-FA-01 failed expiry journal insert rolls batch effects back',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'w3-inv009-failure-product',
          code: 'W3-INV009-FA',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'W3 INV009 failure warehouse',
        code: 'W3-I9F',
      );
      await store.inventory.adjustStock(
        productId: 'w3-inv009-failure-product',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'INV009 failure rollback opening quantity',
        operationReferenceId: 'AUD-T01C-W3-INV009-FA-OPEN',
      );
      final batchRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM inventory_batches "
        "WHERE source_id = 'AUD-T01C-W3-INV009-FA-OPEN' AND deleted_at = ''",
      ).getSingle();
      final batchId = batchRow.read<String>('id');
      final db = SqliteMigrationManager.database!;
      final balanceBefore = await db.customSelect(
        'SELECT quantity FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(balanceBefore.read<double>('quantity'), 5);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-inv009-failure-manager',
          fullName: 'W3 INV009 Failure Manager',
          username: 'w3-inv009-failure-manager',
          passwordHash: '',
          roleId: 'w3-inv009-failure-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'w3-inv009-failure-manager-role',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_expiry_adjustment_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'inventory_waste'
          AND NEW.reference_no = 'W3-INV009-FA'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 expiry adjustment journal failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.adjustExpiryBatchStock(
            productId: 'w3-inv009-failure-product',
            warehouseId: warehouse.id,
            batchId: batchId,
            quantityDelta: -1,
            reason: 'dispose one expired unit under injected journal failure',
            adjustmentCategory: 'expired',
          ),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected W3 expiry adjustment journal failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_abort_expiry_adjustment_journal',
        );
      }

      // The transaction abort is injected after the batch balance update is
      // staged and before journal/movement commit. Verify its full preimage
      // independently from SQLite and the AppStore projection.
      final balanceAfter = await db.customSelect(
        'SELECT quantity FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(balanceAfter.read<double>('quantity'), 5);
      expect(
        await store.inventory.totalStockFromSqlite('w3-inv009-failure-product'),
        5,
      );
      expect(
        await _count(
          'stock_movements',
          "batch_id = ? AND movement_type = 'inventory_loss' AND deleted_at = ''",
          <Variable<Object>>[Variable<String>(batchId)],
        ),
        0,
      );
      expect(
        await _count(
          'journal_entries',
          "reference_type = 'inventory_waste' AND reference_no = ? "
              "AND deleted_at = ''",
          const <Variable<Object>>[Variable<String>('W3-INV009-FA')],
        ),
        0,
      );
      expect(
        await _count(
          'pending_sync_changes',
          "entity_type = 'stock_movement' AND operation = 'adjust_batch' "
              "AND payload_json LIKE ?",
          const <Variable<Object>>[
            Variable<String>('%w3-inv009-failure-product%'),
          ],
        ),
        0,
      );
      expect(
        await _count(
          'sync_events',
          "entity_type = 'stock_movement' AND operation = 'adjust_batch' "
              "AND payload_json LIKE ?",
          const <Variable<Object>>[
            Variable<String>('%w3-inv009-failure-product%'),
          ],
        ),
        0,
      );
      expect(
        store.inventory.stockMovements.where(
          (movement) =>
              movement.batchId == batchId && movement.type == 'inventory_loss',
        ),
        isEmpty,
      );
    },
  );

  // Candidate review for M02-W3 INV-009.retry_idempotency. Identical arguments
  // could be a retry or a second deliberate disposal; this test cannot tell
  // which. The public method has no caller-supplied operation identity.
  test(
    'AUD-T01C-M02-W3-INV009-REPLAY-CANDIDATE identical batch inputs mint distinct operation identities',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm02-w3-batch-replay-product',
          code: 'M02-W3-BATCH-REPLAY',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 batch replay warehouse',
        code: 'M02-W3-BRP',
      );
      await store.inventory.adjustStock(
        productId: 'm02-w3-batch-replay-product',
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'open batch for retry identity candidate',
        operationReferenceId: 'AUD-T01C-M02-W3-INV009-OPEN',
      );
      final batchRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM inventory_batches "
        "WHERE source_id = 'AUD-T01C-M02-W3-INV009-OPEN' AND deleted_at = '' "
        'LIMIT 1',
      ).getSingle();
      final batchId = batchRow.read<String>('id');

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-batch-replay-manager',
          fullName: 'M02 W3 Batch Replay Manager',
          username: 'm02-w3-batch-replay-manager',
          passwordHash: '',
          roleId: 'm02-w3-batch-replay-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'm02-w3-batch-replay-manager-role',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      Future<void> sameRequest() => store.inventory.adjustExpiryBatchStock(
            productId: 'm02-w3-batch-replay-product',
            warehouseId: warehouse.id,
            batchId: batchId,
            quantityDelta: -1,
            reason: 'dispose one expired unit',
            adjustmentCategory: 'expired',
          );

      await sameRequest();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await sameRequest();

      expect(
        await store.inventory.totalStockFromSqlite(
          'm02-w3-batch-replay-product',
        ),
        3,
      );
      final movementRows = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, movement_group_id, quantity
        FROM stock_movements
        WHERE batch_id = ? AND movement_type = 'inventory_loss'
          AND deleted_at = ''
        ORDER BY created_at, id
        ''',
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).get();
      expect(movementRows, hasLength(2));
      expect(
        movementRows.map((row) => row.read<String>('id')).toSet(),
        hasLength(2),
      );
      expect(
        movementRows.map((row) => row.read<String>('movement_group_id')).toSet(),
        hasLength(2),
      );
      expect(
        movementRows.map((row) => row.read<double>('quantity')),
        everyElement(-1),
      );
    },
  );

// Assigned case IDs: AUD-T01C-W11-AUX-015-NORMAL
// Assigned case IDs: AUD-T01C-W11-AUX-015-CALCULATION
// Assigned case IDs: AUD-T01C-W11-AUX-015-PHYSICAL_READS_WRITES
// Assigned case IDs: AUD-T01C-W11-AUX-015-CROSS_MODULE
  // Assigned case IDs: AUD-T01C-W11-AUX-015-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-AUX-015-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-AUX-015-RESTART
  test('AUD-T01C-W11-AUX015-COST-REPAIR: repair restores purchase-backed cost',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-cost-repair-product',
        code: 'W11-COST',
        stock: 0,
        cost: 4,
      ),
    );
    await store.commerce.createPurchase(
      supplierId: 'w11-cost-supplier',
      supplierName: 'W11 cost supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'w11-cost-repair-product',
          productName: 'W11 cost product',
          quantity: 5,
          unitCost: 4,
        ),
      ],
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      '''
      SELECT id, unit_cost FROM inventory_batches
      WHERE product_id = ? AND source_type = 'purchase'
        AND deleted_at = ''
      LIMIT 1
      ''',
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-repair-product'),
      ],
    ).getSingle();
    final batchId = batch.read<String>('id');
    expect(batch.read<double>('unit_cost'), 4);

    await db.customStatement(
      'UPDATE inventory_batches SET unit_cost = 9 WHERE id = ?',
      <Object?>[batchId],
    );
    final repairs = await Future.wait(<Future<ProductCostRepairResult>>[
      ProductCostRepairService(store).repair(),
      ProductCostRepairService(store).repair(),
    ]);
    expect(repairs.map((repair) => repair.repairedBatches).reduce((a, b) => a + b), 1);
    expect(repairs.map((repair) => repair.postedRevaluations).reduce((a, b) => a + b), 1);
    final repaired = repairs.singleWhere((repair) => repair.repairedBatches == 1);
    expect(repaired.unresolvedBatches, 0);
    expect(repaired.inventoryValuation, 20);
    expect(repaired.inventoryDifference.abs(), lessThanOrEqualTo(0.05));
    final repairedBatch = await db.customSelect(
      'SELECT unit_cost FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(repairedBatch.read<double>('unit_cost'), 4);
    final repairedCost = await db.customSelect(
      "SELECT average_cost FROM product_costs WHERE product_id = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-repair-product'),
      ],
    ).getSingle();
    expect(repairedCost.read<double>('average_cost'), 4);

    final second = await ProductCostRepairService(store).repair();
    expect(second.repairedBatches, 0);
    expect(second.postedRevaluations, 0);
    final persistedAfterRestart = await _afterSqliteRestart(store, (reopened) async {
      final cost = await SqliteMigrationManager.database!.customSelect(
        "SELECT average_cost FROM product_costs WHERE product_id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>('w11-cost-repair-product'),
        ],
      ).getSingle();
      return (
        reopened.catalog.products
            .singleWhere((product) => product.id == 'w11-cost-repair-product')
            .usdCost,
        cost.read<double>('average_cost'),
      );
    });
    expect(persistedAfterRestart.$1, 4);
    expect(persistedAfterRestart.$2, 4);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-011-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-011-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-011-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-011-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-011-SYNC
  // Assigned case IDs: AUD-T01C-W11-INV-011-RESTART
  // Assigned case IDs: AUD-T01C-W11-AUX-015-FAILURE_ATOMICITY
  test('AUD-T01C-W11-AUX015-ATOMICITY: failed repair preserves source values',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-cost-atomic-product',
        code: 'W11-COST-ATOMIC',
        stock: 0,
        cost: 4,
      ),
    );
    await store.commerce.createPurchase(
      supplierId: 'w11-cost-atomic-supplier',
      supplierName: 'W11 cost atomic supplier',
      receiveNow: true,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'w11-cost-atomic-product',
          productName: 'W11 cost atomic product',
          quantity: 5,
          unitCost: 4,
        ),
      ],
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      "SELECT id FROM inventory_batches WHERE product_id = ? AND source_type = 'purchase' AND deleted_at = '' LIMIT 1",
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-atomic-product'),
      ],
    ).getSingle();
    final batchId = batch.read<String>('id');
    await db.customStatement(
      'UPDATE inventory_batches SET unit_cost = 9 WHERE id = ?',
      <Object?>[batchId],
    );
    await db.customStatement('''
      CREATE TRIGGER w11_repair_abort
      BEFORE UPDATE OF unit_cost ON inventory_batches
      WHEN NEW.id = '$batchId' AND NEW.unit_cost <> OLD.unit_cost
      BEGIN
        SELECT RAISE(ABORT, 'injected repair write failure');
      END
    ''');
    await expectLater(ProductCostRepairService(store).repair(), throwsA(anything));
    await db.customStatement('DROP TRIGGER w11_repair_abort');

    final unchanged = await db.customSelect(
      'SELECT unit_cost FROM inventory_batches WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(unchanged.read<double>('unit_cost'), 9);
    final productCost = await db.customSelect(
      "SELECT average_cost FROM product_costs WHERE product_id = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[
        Variable<String>('w11-cost-atomic-product'),
      ],
    ).getSingle();
    expect(productCost.read<double>('average_cost'), 4);
  });

  // Assigned case IDs: AUD-T01C-W11-INV-011-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-011-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-011-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-011-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-011-SYNC
  // Assigned case IDs: AUD-T01C-W11-INV-011-RESTART
  test('AUD-T01C-W11-INV011-REVIEW: correction review is authorized and idempotent',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final now = DateTime.utc(2026, 6, 12, 9);
    final movement = StockMovement(
      id: 'w11-auto-correction-review',
      productId: 'w11-review-product',
      productName: 'W11 review fixture',
      type: 'auto_correction',
      quantity: -1,
      date: now,
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
      deviceId: store.runtime.identity.deviceId,
    );
    await BusinessSqliteStore.upsertEntityPayloads(
      db,
      'stock_movements_v1',
      <Map<String, dynamic>>[movement.toJson()],
    );
    await store.runtime.refreshAfterDatabaseChange('stock_movements_v1');

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-correction-viewer',
        fullName: 'W11 Correction Viewer',
        username: 'w11-correction-viewer',
        passwordHash: '',
        roleId: 'w11-correction-viewer-role',
      ),
      currentRole: 'w11-correction-viewer-role',
      permissions: const <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.reviewAutoCorrection(movement.id, note: 'not allowed'),
      throwsStateError,
    );
    final afterDenied = await db.customSelect(
      'SELECT reviewed_at, version FROM stock_movements WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(movement.id)],
    ).getSingle();
    expect((afterDenied.data['reviewed_at']?.toString() ?? '').trim(), isEmpty);
    expect(afterDenied.read<int>('version'), 1);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w11-correction-manager',
        fullName: 'W11 Correction Manager',
        username: 'w11-correction-manager',
        passwordHash: '',
        roleId: 'w11-correction-manager-role',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'w11-correction-manager-role',
      permissions: const <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );
    final notCorrection = movement.copyWith(
      id: 'w11-not-correction-review',
      type: 'sale',
    );
    await BusinessSqliteStore.upsertEntityPayloads(
      db,
      'stock_movements_v1',
      <Map<String, dynamic>>[notCorrection.toJson()],
    );
    await store.runtime.refreshAfterDatabaseChange('stock_movements_v1');
    await expectLater(
      store.inventory.reviewAutoCorrection(notCorrection.id),
      throwsStateError,
    );
    final wrongType = await db.customSelect(
      'SELECT reviewed_at, version FROM stock_movements WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(notCorrection.id)],
    ).getSingle();
    expect((wrongType.data['reviewed_at']?.toString() ?? '').trim(), isEmpty);
    expect(wrongType.read<int>('version'), 1);

    await Future.wait(<Future<void>>[
      store.inventory.reviewAutoCorrection(movement.id, note: 'verified count'),
      store.inventory.reviewAutoCorrection(movement.id, note: 'duplicate review'),
    ]);
    final reviewed = await db.customSelect(
      '''
      SELECT reviewed_at, reviewed_by, review_note, version, sync_status
      FROM stock_movements WHERE id = ?
      ''',
      variables: <Variable<Object>>[Variable<String>(movement.id)],
    ).getSingle();
    expect(reviewed.data['reviewed_at'], isNotNull);
    expect(reviewed.read<String>('reviewed_by'), 'W11 Correction Manager');
    expect(reviewed.read<String>('review_note'), 'verified count');
    expect(reviewed.read<int>('version'), 2);
    expect(reviewed.read<String>('sync_status'), 'pending');
    await store.inventory.reviewAutoCorrection(movement.id, note: 'later replay');
    final afterReplay = await db.customSelect(
      'SELECT review_note, version FROM stock_movements WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(movement.id)],
    ).getSingle();
    expect(afterReplay.read<String>('review_note'), 'verified count');
    expect(afterReplay.read<int>('version'), 2);
    expect(
      await _count(
        'sync_events',
        "entity_type = 'stock_movement' AND entity_id = ? AND operation = 'review'",
        <Variable<Object>>[Variable<String>(movement.id)],
      ),
      1,
    );
    final reviewedAfterRestart = await _afterSqliteRestart(
      store,
      (reopened) async => reopened.inventory.stockMovements
          .singleWhere((item) => item.id == movement.id),
    );
    expect(reviewedAfterRestart.isReviewed, isTrue);
    expect(reviewedAfterRestart.reviewNote, 'verified count');
  });

  // Assigned case IDs: AUD-T01C-W11-AUX-063-CONCURRENCY
  test('AUD-T01C-W11-AUX063-CUTOVER-RACE: concurrent closure creates one cutover',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    const storeId = 'w11-phase4-concurrent-store';
    const productId = 'w11-phase4-concurrent-product';
    final product = Product(
      id: productId,
      name: 'W11 cutover product',
      code: 'W11-CUTOVER',
      price: 10,
      cost: 2.5,
      usdCost: 2.5,
      stock: 0,
      category: 'W11',
      trackStock: true,
      expiryTrackingEnabled: false,
      storeId: storeId,
      branchId: 'main',
      createdAt: DateTime.utc(2026, 6, 12),
      updatedAt: DateTime.utc(2026, 6, 12),
    );
    await BusinessSqliteStore.upsertEntityPayloads(
      db,
      BusinessSqliteStore.productsKey,
      <Map<String, dynamic>>[product.toJson()],
    );
    await db.customStatement(
      '''
      INSERT INTO warehouse_inventory
        (id, store_id, branch_id, warehouse_id, product_id, quantity,
         created_at, updated_at, device_id, last_modified_by_device_id,
         sync_status, version)
      VALUES (?, ?, 'main', 'main', ?, 5, '2026-06-12T00:00:00.000Z',
              '2026-06-12T00:00:00.000Z', 'w11-device', 'w11-device',
              'pending', 1)
      ''',
      <Object?>['$storeId::main::$productId', storeId, productId],
    );
    final service = UnifiedBatchPhase4ClosureService(db);
    final closedAt = DateTime.utc(2026, 6, 12, 1);
    await Future.wait(<Future<dynamic>>[
      service.close(
        storeId: storeId,
        branchId: 'main',
        deviceId: 'w11-device',
        closedAt: closedAt,
      ),
      service.close(
        storeId: storeId,
        branchId: 'main',
        deviceId: 'w11-device',
        closedAt: closedAt,
      ),
    ]);
    final cutovers = await db.customSelect(
      'SELECT COUNT(*) AS n FROM unified_batch_cutovers WHERE store_id = ?',
      variables: const <Variable<Object>>[Variable<String>(storeId)],
    ).getSingle();
    expect((cutovers.data['n'] as num).toInt(), 1);
    final balances = await db.customSelect(
      '''
      SELECT COALESCE(SUM(quantity), 0) AS quantity
      FROM inventory_batch_balances
      WHERE store_id = ? AND warehouse_id = 'main' AND product_id = ?
      ''',
      variables: const <Variable<Object>>[
        Variable<String>(storeId),
        Variable<String>(productId),
      ],
    ).getSingle();
    expect((balances.data['quantity'] as num).toDouble(), 5);
  });


  // AUD-T01C-M02-W3-INV009-CALCULATION
  test('AUD-T01C-M02-W3-INV009-CALCULATION positive batch adjustment values stock and journal at batch cost',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w3-inv009-calc-product';
    const openingOperationId = 'm02-w3-inv009-calc-opening';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M02-INV009-CALC',
        stock: 0,
        cost: 4,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'M02 INV009 calculation warehouse',
      code: 'M02-INV009-CALC',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'calculation baseline',
      operationReferenceId: openingOperationId,
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      "SELECT id, unit_cost FROM inventory_batches WHERE source_id = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[
        Variable<String>(openingOperationId),
      ],
    ).getSingle();
    final batchId = batch.read<String>('id');
    expect(batch.read<double>('unit_cost'), 4);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w3-inv009-calc-manager',
        fullName: 'M02 INV009 Calculation Manager',
        username: 'm02-w3-inv009-calc-manager',
        passwordHash: '',
        roleId: 'm02-w3-inv009-calc-manager',
        extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
      ),
      currentRole: 'M02 INV009 Calculation Manager',
      permissions: <String>{AppPermission.inventoryCorrectionsManage},
      rememberLogin: false,
    );

    await store.inventory.adjustExpiryBatchStock(
      productId: productId,
      warehouseId: warehouse.id,
      batchId: batchId,
      quantityDelta: 2,
      reason: 'add two counted units',
    );

    final balance = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(batchId),
        Variable<String>(warehouse.id),
      ],
    ).getSingle();
    expect(balance.read<double>('quantity'), 7);
    final movement = await db.customSelect(
      "SELECT movement_group_id, quantity, unit_cost FROM stock_movements WHERE batch_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(batchId)],
    ).getSingle();
    expect(movement.read<double>('quantity'), 2);
    expect(movement.read<double>('unit_cost'), 4);
    final journal = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'inventory_adjustment' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[
        Variable<String>(movement.read<String>('movement_group_id')),
      ],
    ).getSingle();
    final lines = await db.customSelect(
      'SELECT debit, credit FROM journal_lines WHERE entry_id = ?',
      variables: <Variable<Object>>[Variable<String>(journal.read<String>('id'))],
    ).get();
    expect(lines, hasLength(2));
    expect(lines.fold<double>(0, (sum, row) => sum + row.read<double>('debit')), 8);
    expect(lines.fold<double>(0, (sum, row) => sum + row.read<double>('credit')), 8);
  });

}
