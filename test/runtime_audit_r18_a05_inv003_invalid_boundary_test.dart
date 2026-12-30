import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/product_costing.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('INV-003 production writer rejects non-batch costing before mutation',
      () async {
    final fixture = await M03Fixture.open(useProductionStorePolicy: true);
    final store = fixture.store;
    final db = fixture.database;
    expect(LocalDatabaseService.canQueryBusinessSqlite, isTrue);
    expect(LocalDatabaseService.isSqliteDatabaseForTesting, isFalse);
    expect(LocalDatabaseService.isInMemoryStoreForTesting, isFalse);

    Future<List<Object?>> readState() async {
      await LocalDatabaseService.flushPendingWrites();
      return [
        (await db.customSelect('SELECT * FROM costing_method_history ORDER BY id')
            .get()).map((row) => row.data).toList(),
        (await db.customSelect(
          "SELECT * FROM settings WHERE key = 'inventory_costing_method_v1'",
        ).get()).map((row) => row.data).toList(),
        (await db.customSelect('SELECT * FROM sync_events ORDER BY id').get())
            .map((row) => row.data).toList(),
      ];
    }

    await store.inventory.setInventoryCostingMethod(
      InventoryCostingMethod.batch,
      reason: 'Allowed production costing',
    );
    final durable = await readState();
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    expect(store.catalog.costingMethodHistory, isNotEmpty);
    final liveHistory =
        store.catalog.costingMethodHistory.map((row) => row.toJson()).toList();
    var notifications = 0;
    store.addListener(() => notifications++);

    await expectLater(
      store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'Unsupported production selection',
      ),
      throwsA(isA<StateError>().having(
        (error) => error.message,
        'message',
        contains('permanently locked to Unified Batch'),
      )),
    );
    expect(await readState(), durable);
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    expect(store.catalog.costingMethodHistory.map((row) => row.toJson()),
        liveHistory);
    expect(notifications, 0);
  });

  test('INV-003 legacy costing remains available in the test-store control',
      () async {
    final fixture = await M03Fixture.open();
    expect(LocalDatabaseService.isSqliteDatabaseForTesting, isTrue);
    await fixture.store.inventory.setInventoryCostingMethod(
      InventoryCostingMethod.fifo,
      reason: 'Legacy test-store control',
    );
    expect(fixture.store.inventory.inventoryCostingMethod,
        InventoryCostingMethod.fifo);
  });
}
