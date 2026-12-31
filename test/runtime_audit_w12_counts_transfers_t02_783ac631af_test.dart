// T02 targeted integration: 1bc2ba2df87d487376cbe56bd635cf6e0f7fccf9
// Original witness: test/runtime_audit_w12_counts_transfers_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_count.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _countRows(String table, String where, List<Variable<Object>> vars) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: vars,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<double> _warehouseQuantity(
  AppStore store,
  String productId,
  String warehouseId,
) =>
    support.sqliteWarehouseQuantity(
      productId: productId,
      warehouseId: warehouseId,
      storeId: store.runtime.identity.storeId,
    );

Future<bool> _completes(Future<void> operation) async {
  try {
    await operation;
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _denyInventoryOperations(AppStore store) async {
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'w12-readonly',
      fullName: 'W12 Read Only',
      username: 'w12-readonly',
      passwordHash: '',
      roleId: 'w12-readonly',
    ),
    currentRole: 'W12 Read Only',
    permissions: <String>{},
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);













  // AUD-T01C-W12-INV017-CONCURRENCY
  // AUD-T01C-M02-W3-INV-017-C-01
  test('AUD-T01C-W12-INV017-CONCURRENCY approval and cancellation have one durable winner',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(id: 'w12-count-lifecycle-race', code: 'W12-CLR', stock: 0, cost: 4),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'W12 count lifecycle race',
      code: 'W12-CLR',
    );
    final session = await store.inventory.createInventoryCountSession(
      warehouseId: warehouse.id,
    );
    await store.inventory.countInventoryLine(
      sessionId: session.id,
      productId: 'w12-count-lifecycle-race',
      countedQty: 5,
    );

    final outcomes = await Future.wait<bool>(<Future<bool>>[
      _completes(store.inventory.approveInventoryCount(session.id)),
      _completes(store.inventory.cancelInventoryCount(session.id)),
    ]);
    expect(outcomes.where((value) => value).length, 1);
    expect(outcomes.where((value) => !value).length, 1);

    final persisted = (await BusinessSqliteStore.readInventoryCounts(
      SqliteMigrationManager.database!,
    )).singleWhere((item) => item.id == session.id);
    expect(persisted.status, anyOf('approved', 'cancelled'));
    final movementCount = await _countRows(
      'stock_movements',
      "reference_id = ? AND movement_type = 'count_adjustment' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(session.id)],
    );
    final journalCount = await _countRows(
      'journal_entries',
      "reference_type = 'inventory_count' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(session.id)],
    );
    if (persisted.status == 'approved') {
      expect(movementCount, 1);
      expect(journalCount, 1);
      expect(await _warehouseQuantity(store, 'w12-count-lifecycle-race', warehouse.id), 5);
    } else {
      expect(movementCount, 0);
      expect(journalCount, 0);
      expect(await _warehouseQuantity(store, 'w12-count-lifecycle-race', warehouse.id), 0);
    }
  });






  // AUD-T01C-M02-W3-INV017-FAILURE_ATOMICITY

}
