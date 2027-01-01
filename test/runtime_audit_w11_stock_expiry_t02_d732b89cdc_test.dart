// T02 targeted integration: 7044ed9c3c430381537082ba593838a73f9e7780
// Original witness: test/runtime_audit_w11_stock_expiry_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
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


  // Assigned case IDs: AUD-T01C-W11-INV-033-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-006-REVERSAL
  // Assigned case IDs: AUD-T01C-W11-INV-007-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-007-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-007-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-007-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-007-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-006-RESTART
// Assigned case IDs: AUD-T01C-W11-INV-007-RESTART

  // Assigned case IDs: AUD-T01C-W11-INV-006-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-006-SYNC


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
        throwsA(predicate<Object>((error) =>
            error.toString().contains('injected expiry reversal journal failure'))),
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


// Assigned case IDs: AUD-T01C-W11-INV-004-RESTART
  // Assigned case IDs: AUD-T01C-W11-AUX-063-RESTART

// Assigned case IDs: AUD-T01C-W11-INV-002-NORMAL
// Assigned case IDs: AUD-T01C-W11-INV-002-PHYSICAL_READS_WRITES
// Assigned case IDs: AUD-T01C-W11-INV-002-CROSS_MODULE
// Assigned case IDs: AUD-T01C-W11-INV-002-RETRY_IDEMPOTENCY
// Assigned case IDs: AUD-T01C-W11-INV-002-RESTART

  // Assigned case IDs: AUD-T01C-W11-INV-002-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-002-CONCURRENCY

  // Assigned case IDs: AUD-T01C-W11-INV-002-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-002-FAILURE_ATOMICITY

// Assigned case IDs: AUD-T01C-W11-INV-003-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-003-RESTART

  // Assigned case IDs: AUD-T01C-W11-INV-003-FAILURE_ATOMICITY

  // Assigned case IDs: AUD-T01C-W11-INV-003-PERMISSIONS

// Assigned case IDs: AUD-T01C-W11-INV-005-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-005-RETRY_IDEMPOTENCY
// Assigned case IDs: AUD-T01C-W11-INV-005-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-005-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-005-RESTART

// Assigned case IDs: AUD-T01C-W11-INV-009-PERMISSIONS
// Assigned case IDs: AUD-T01C-W11-INV-009-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-INV-009-FAILURE_ATOMICITY
// Assigned case IDs: AUD-T01C-W11-INV-009-SYNC
// Assigned case IDs: AUD-T01C-W11-INV-009-RESTART

  // Candidate review for M02-W3 INV-009.retry_idempotency. Identical arguments
  // could be a retry or a second deliberate disposal; this test cannot tell
  // which. The public method has no caller-supplied operation identity.

// Assigned case IDs: AUD-T01C-W11-AUX-015-NORMAL
// Assigned case IDs: AUD-T01C-W11-AUX-015-CALCULATION
// Assigned case IDs: AUD-T01C-W11-AUX-015-PHYSICAL_READS_WRITES
// Assigned case IDs: AUD-T01C-W11-AUX-015-CROSS_MODULE
  // Assigned case IDs: AUD-T01C-W11-AUX-015-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-AUX-015-CONCURRENCY
// Assigned case IDs: AUD-T01C-W11-AUX-015-RESTART

  // Assigned case IDs: AUD-T01C-W11-INV-011-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-011-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-011-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-011-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-011-SYNC
  // Assigned case IDs: AUD-T01C-W11-INV-011-RESTART
  // Assigned case IDs: AUD-T01C-W11-AUX-015-FAILURE_ATOMICITY

  // Assigned case IDs: AUD-T01C-W11-INV-011-INVALID_BOUNDARY
  // Assigned case IDs: AUD-T01C-W11-INV-011-PERMISSIONS
  // Assigned case IDs: AUD-T01C-W11-INV-011-PHYSICAL_READS_WRITES
  // Assigned case IDs: AUD-T01C-W11-INV-011-RETRY_IDEMPOTENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-CONCURRENCY
  // Assigned case IDs: AUD-T01C-W11-INV-011-FAILURE_ATOMICITY
  // Assigned case IDs: AUD-T01C-W11-INV-011-SYNC
  // Assigned case IDs: AUD-T01C-W11-INV-011-RESTART

  // Assigned case IDs: AUD-T01C-W11-AUX-063-CONCURRENCY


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
