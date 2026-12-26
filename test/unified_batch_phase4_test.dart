import 'dart:io';

import 'helpers/app_store_source.dart';
import 'helpers/settings_page_source.dart';
import 'helpers/business_sqlite_store_source.dart';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/unified_batch_phase4_closure_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/product.dart';

import 'helpers/dart_library_source.dart';

Product _product({required String id, required bool expiry}) => Product(
      id: id,
      name: id,
      code: id.toUpperCase(),
      price: 10,
      cost: 2.5,
      usdCost: 2.5,
      stock: 0,
      category: 'Phase4',
      trackStock: true,
      expiryTrackingEnabled: expiry,
      storeId: 'store-1',
      branchId: 'main',
      createdAt: DateTime.utc(2026, 8, 29),
      updatedAt: DateTime.utc(2026, 8, 29),
    );

Future<void> _persistProduct(
  VentioDriftDatabase db,
  Product product,
) async {
  await BusinessSqliteStore.upsertEntityPayloads(
    db,
    BusinessSqliteStore.productsKey,
    <Map<String, dynamic>>[product.toJson()],
  );
}

Future<void> _warehouseQty(
  VentioDriftDatabase db,
  Product product,
  double quantity,
) async {
  const at = '2026-08-29T00:00:00.000Z';
  await db.customStatement(
    '''
    INSERT INTO warehouse_inventory
      (id, store_id, branch_id, warehouse_id, product_id, quantity,
       created_at, updated_at, device_id, last_modified_by_device_id,
       sync_status, version)
    VALUES (?, 'store-1', 'main', 'main', ?, ?, ?, ?, 'device-1',
            'device-1', 'pending', 1)
    ''',
    <Object?>['store-1::main::${product.id}', product.id, quantity, at, at],
  );
}

void main() {
  test('phase 4 closes non-expiry inventory into Unified Batch idempotently',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-plain', expiry: false);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, 7);
    // AUD-T01C-M02-W2-AUX-063-CALC-01: the cutover must derive opening
    // valuation from the matching durable movement quantity and carrying value.
    await db.customStatement(
      '''
      INSERT INTO stock_movements
        (id, entity_type, created_at, updated_at, deleted_at, device_id,
         sync_status, store_id, branch_id, version, sort_index, product_id,
         product_name, movement_type, quantity, movement_date, reference_id,
         reference_no, reason, adjustment_category, notes, evidence_ref,
         warehouse_id, warehouse_name, unit_cost, last_modified_by_device_id)
      VALUES ('phase4-opening-move', 'stock_movement',
              '2026-08-29T00:00:00.000Z', '2026-08-29T00:00:00.000Z', '',
              'device-1', 'pending', 'store-1', 'main', 1, 0,
              'phase4-plain', 'phase4-plain', 'purchase', 7,
              '2026-08-29T00:00:00.000Z', '', '', '', '', '', '',
              'main', 'Main warehouse', 3.25, 'device-1')
      ''',
    );

    final service = UnifiedBatchPhase4ClosureService(db);
    final first = await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      closedAt: DateTime.utc(2026, 8, 29, 1),
    );
    final second = await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      closedAt: DateTime.utc(2026, 8, 29, 2),
    );

    expect(first.cutoversCreated, 1);
    expect(second.cutoversCreated, 0);
    final qty = await db
        .customSelect(
          "SELECT COALESCE(SUM(quantity), 0) AS qty FROM inventory_batch_balances WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-plain'",
        )
        .getSingle();
    expect((qty.data['qty'] as num).toDouble(), 7);
    final calculatedOpeningCost = await db.customSelect(
      '''
      SELECT b.unit_cost
      FROM inventory_batch_balances bb
      INNER JOIN inventory_batches b ON b.id = bb.batch_id
      WHERE bb.store_id = 'store-1'
        AND bb.warehouse_id = 'main'
        AND bb.product_id = 'phase4-plain'
        AND bb.quantity > 0
      ''',
    ).getSingle();
    expect((calculatedOpeningCost.data['unit_cost'] as num).toDouble(), 3.25);
    final method = await db
        .customSelect(
          "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
        )
        .getSingle();
    expect(method.data['value'], 'batch');
    final history = await db
        .customSelect(
          "SELECT method FROM costing_method_history WHERE deleted_at = '' AND trim(effective_to) = ''",
        )
        .get();
    expect(history, hasLength(1));
    expect(history.single.data['method'], 'batch');
    final meta = await db
        .customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
        )
        .getSingleOrNull();
    expect(meta, isNotNull);
    expect(meta!.data['value'], '2026-08-29T01:00:00.000Z');
  });

  test(
    'AUD-T01C-M02-W2-AUX-063-FA-01 cutover insert failure rolls back all closure state',
    () async {
      final db = VentioDriftDatabase(NativeDatabase.memory());
      await db.initializeFoundation();
      addTearDown(db.close);
      final product = _product(id: 'phase4-atomic', expiry: false);
      await _persistProduct(db, product);
      await _warehouseQty(db, product, 4);
      await db.customStatement('''
        CREATE TRIGGER w2_reject_phase4_batch
        BEFORE INSERT ON inventory_batches
        BEGIN
          SELECT RAISE(ABORT, 'injected phase 4 batch insert failure');
        END
      ''');

      try {
        await expectLater(
          UnifiedBatchPhase4ClosureService(db).close(
            storeId: 'store-1',
            branchId: 'main',
            deviceId: 'device-1',
            closedAt: DateTime.utc(2026, 8, 29, 1),
          ),
          throwsA(anything),
        );

        final batchRows = await db.customSelect(
          "SELECT COUNT(*) AS n FROM inventory_batches WHERE store_id = 'store-1' AND product_id = 'phase4-atomic'",
        ).getSingle();
        final balanceRows = await db.customSelect(
          "SELECT COUNT(*) AS n FROM inventory_batch_balances WHERE store_id = 'store-1' AND product_id = 'phase4-atomic'",
        ).getSingle();
        final closure = await db.customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
        ).getSingleOrNull();
        final costingMethod = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'inventory_costing_method_v1'",
        ).getSingleOrNull();
        expect(batchRows.read<int>('n'), 0);
        expect(balanceRows.read<int>('n'), 0);
        expect(closure, isNull);
        expect(costingMethod, isNull);
        final sourceQuantity = await db.customSelect(
          "SELECT quantity FROM warehouse_inventory WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-atomic'",
        ).getSingle();
        expect((sourceQuantity.data['quantity'] as num).toDouble(), 4);
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_phase4_batch',
        );
      }
    },
  );

  test('phase 4 repairs duplicate post-cutover costing rows idempotently',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-history-repair', expiry: false);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, 5);

    final service = UnifiedBatchPhase4ClosureService(db);
    final closedAt = DateTime.utc(2026, 8, 29, 1);
    await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      closedAt: closedAt,
    );

    const openBugAt = '2026-08-30T01:00:00.000Z';
    await db.customStatement(
      '''
      INSERT INTO costing_method_history
        (id, entity_type, created_at, updated_at, deleted_at, device_id,
         sync_status, store_id, branch_id, version, last_modified_by_device_id,
         sort_index, method, effective_from, effective_to, reason)
      VALUES ('costing_lazy_bug', 'costing_method_history', ?, ?, '',
              'device-1', 'pending', 'store-1', 'main', 1, 'device-1', 0,
              'batch', ?, '', 'Initial costing method')
      ''',
      <Object?>[openBugAt, openBugAt, openBugAt],
    );

    // Simulate an older repair that produced an impossible negative interval.
    await db.customStatement(
      '''
      INSERT INTO costing_method_history
        (id, entity_type, created_at, updated_at, deleted_at, device_id,
         sync_status, store_id, branch_id, version, last_modified_by_device_id,
         sort_index, method, effective_from, effective_to, reason)
      VALUES ('costing_bad_interval', 'costing_method_history', ?, ?, '',
              'device-1', 'pending', 'store-1', 'main', 1, 'device-1', 0,
              'batch', ?, '2026-08-29T01:00:00.000Z',
              'Initial costing method')
      ''',
      <Object?>[openBugAt, openBugAt, openBugAt],
    );

    await service.markBlocked(
      error: StateError('simulated duplicate costing history id'),
      blockedAt: DateTime.utc(2026, 8, 30, 2),
    );

    final retry = await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      closedAt: DateTime.utc(2026, 8, 30, 3),
    );

    expect(retry.closedAt, closedAt);
    final openRows = await db
        .customSelect(
          "SELECT id, method FROM costing_method_history WHERE deleted_at = '' AND trim(effective_to) = ''",
        )
        .get();
    expect(openRows, hasLength(1));
    expect(
      openRows.single.data['id'],
      'unified_batch_phase4_${closedAt.microsecondsSinceEpoch}',
    );
    expect(openRows.single.data['method'], 'batch');

    final repaired = await db
        .customSelect(
          "SELECT id, effective_from, effective_to FROM costing_method_history WHERE id IN ('costing_lazy_bug', 'costing_bad_interval') ORDER BY id",
        )
        .get();
    expect(repaired, hasLength(2));
    for (final row in repaired) {
      expect(row.data['effective_to'], row.data['effective_from']);
    }

    final state = await db
        .customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_state'",
        )
        .getSingle();
    expect(state.data['value'], 'completed');
    final error = await db
        .customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_error'",
        )
        .getSingle();
    expect(error.data['value'], '');
  });

  test(
      'phase 4 converts allowed negative warehouse stock into a tracked deficit',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-negative', expiry: false);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, -3);

    final service = UnifiedBatchPhase4ClosureService(db);
    final first = await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      allowNegativeStock: true,
      closedAt: DateTime.utc(2026, 8, 29, 1),
    );
    final second = await service.close(
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'device-1',
      allowNegativeStock: true,
      closedAt: DateTime.utc(2026, 8, 29, 2),
    );

    expect(first.cutoversCreated, 1);
    expect(second.cutoversCreated, 0);

    final warehouse = await db
        .customSelect(
          "SELECT quantity FROM warehouse_inventory WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-negative'",
        )
        .getSingle();
    expect((warehouse.data['quantity'] as num).toDouble(), -3);

    final physical = await db
        .customSelect(
          "SELECT COALESCE(SUM(quantity), 0) AS qty FROM inventory_batch_balances WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-negative'",
        )
        .getSingle();
    expect((physical.data['qty'] as num).toDouble(), 0);

    final deficit = await db
        .customSelect(
          "SELECT COALESCE(SUM(quantity_open), 0) AS qty, COUNT(*) AS count FROM inventory_stock_deficits WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-negative' AND status = 'open'",
        )
        .getSingle();
    expect((deficit.data['qty'] as num).toDouble(), 3);
    expect((deficit.data['count'] as num).toInt(), 1);

    final deficitBatch = await db
        .customSelect(
          "SELECT supplier_batch_number, source_type FROM inventory_batches WHERE store_id = 'store-1' AND product_id = 'phase4-negative' AND source_type = 'inventory_deficit'",
        )
        .getSingle();
    expect(
        deficitBatch.data['supplier_batch_number'], 'NEGATIVE-STOCK-DEFICIT');
    expect(deficitBatch.data['source_type'], 'inventory_deficit');
  });

  test('phase 4 still rejects negative warehouse stock when policy disables it',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-negative-blocked', expiry: false);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, -2);

    await expectLater(
      UnifiedBatchPhase4ClosureService(db).close(
        storeId: 'store-1',
        branchId: 'main',
        deviceId: 'device-1',
        allowNegativeStock: false,
        closedAt: DateTime.utc(2026, 8, 29, 1),
      ),
      throwsA(isA<StateError>()),
    );

    final deficit = await db
        .customSelect(
          "SELECT COUNT(*) AS count FROM inventory_stock_deficits WHERE store_id = 'store-1' AND product_id = 'phase4-negative-blocked'",
        )
        .getSingle();
    expect((deficit.data['count'] as num).toInt(), 0);
    final meta = await db
        .customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
        )
        .getSingleOrNull();
    expect(meta, isNull);
  });

  test('phase 4 can participate in an outer snapshot transaction rollback',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-atomic', expiry: false);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, -1);

    await expectLater(
      db.transaction(() async {
        await db.customStatement(
          "INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES ('snapshot_atomic_probe', 'written', '2026-08-29T00:00:00.000Z')",
        );
        await UnifiedBatchPhase4ClosureService(db).close(
          storeId: 'store-1',
          branchId: 'main',
          deviceId: 'device-1',
          allowNegativeStock: false,
          alreadyInTransaction: true,
          closedAt: DateTime.utc(2026, 8, 29, 1),
        );
      }),
      throwsA(isA<StateError>()),
    );

    final probe = await db
        .customSelect(
          "SELECT value FROM settings WHERE key = 'snapshot_atomic_probe'",
        )
        .getSingleOrNull();
    expect(probe, isNull);
  });

  test('phase 4 refuses anonymous expiry stock', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    addTearDown(db.close);
    final product = _product(id: 'phase4-expiry', expiry: true);
    await _persistProduct(db, product);
    await _warehouseQty(db, product, 4);

    await expectLater(
      UnifiedBatchPhase4ClosureService(db).close(
        storeId: 'store-1',
        branchId: 'main',
        deviceId: 'device-1',
        closedAt: DateTime.utc(2026, 8, 29, 1),
      ),
      throwsA(anything),
    );
    final meta = await db
        .customSelect(
          "SELECT value FROM migration_meta WHERE key = 'unified_batch_phase4_closed_at'",
        )
        .getSingleOrNull();
    expect(meta, isNull);
  });

  test('product-only lazy loading cannot seed duplicate costing history', () {
    final orchestration =
        readDartLibrarySource('lib/data/app_store_orchestration.dart');
    final catalog = readDartLibrarySource(
        'lib/data/app_store_catalog_parties_expenses.dart');
    final costing = readDartLibrarySource(
      'lib/data/app_store_pricing_costing_policy.dart',
    );

    final productsStart =
        orchestration.indexOf('Future<void> _ensureProductsLoadedImpl()');
    final customersStart = orchestration.indexOf(
      'Future<void> _ensureCustomersLoaded()',
      productsStart,
    );
    expect(productsStart, greaterThanOrEqualTo(0));
    expect(customersStart, greaterThan(productsStart));
    final productLoadBlock =
        orchestration.substring(productsStart, customersStart);
    expect(productLoadBlock, isNot(contains('_ensureCostingMethodHistory();')));

    expect(
      catalog,
      contains('await _ensureCostingMethodHistoryLoaded();'),
    );
    expect(
      costing,
      contains('if (_costingMethodHistory.isNotEmpty) return;'),
    );
  });

  test('phase 4 production source locks costing and values inventory by batch',
      () {
    final store = readAppStoreImplementationSource();
    final settings = readSettingsPageImplementationSource();
    final integrity = readDartLibrarySource(
        'lib/core/services/accounting_production_integrity_service.dart');
    final dashboard = readBusinessSqliteStoreImplementationSource();
    final snapshot =
        File('lib/core/snapshot/unified_snapshot.dart').readAsStringSync();
    final recovery = readDartLibrarySource('lib/data/app_store_recovery.dart');

    expect(
      store,
      contains('Inventory costing is permanently locked to Unified Batch'),
    );
    expect(settings, contains("title: Text(tr.text('unified_batch'))"));
    expect(
      settings,
      contains("subtitle: Text(tr.text('unified_batch_fixed_desc'))"),
    );
    expect(
        settings, isNot(contains('SegmentedButton<InventoryCostingMethod>')));
    expect(integrity, contains('unified_batch_quantity_mismatch'));
    expect(integrity, contains('SUM(bb.quantity * b.unit_cost)'));
    expect(dashboard, contains('SUM(bb.quantity * b.unit_cost)'));
    expect(snapshot, contains("'inventoryBatches'"));
    expect(snapshot, contains("'inventoryBatchBalances'"));
    expect(
        recovery, contains("_snapshotListMaps(decoded, 'inventoryBatches')"));
    expect(
      recovery,
      contains("_snapshotListMaps(decoded, 'inventoryBatchBalances')"),
    );
  });
}
