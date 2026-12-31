// T02 targeted integration: 4cec6035c0abbbf4ab051336309a711c424b2c1d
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
  test('AUD-T01C-M02-W2-INV-010-PH-01 reversal reads and writes exact batch rows',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w11-batch-product',
        code: 'W11-BATCH',
        stock: 0,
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
    final durableBatchBalance = await db.customSelect(
      '''
      SELECT COALESCE(SUM(quantity), 0) AS quantity
      FROM inventory_batch_balances
      WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
        AND batch_id = ?
      ''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        const Variable<String>('w11-batch-product'),
        Variable<String>(batchId),
      ],
    ).getSingle();
    expect(durableBatchBalance.read<double>('quantity'), 5);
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
}
