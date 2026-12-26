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
    final pendingBefore = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
    ).getSingle();
    final syncEventsBefore = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM sync_events',
    ).getSingle();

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
    final sourceWarehouse = await db.customSelect(
      '''SELECT store_id, warehouse_id, product_id, quantity
         FROM warehouse_inventory
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: const <Variable<Object>>[
        Variable<String>('store-1'),
        Variable<String>('main'),
        Variable<String>('phase4-plain'),
      ],
    ).getSingle();
    expect(sourceWarehouse.read<String>('store_id'), 'store-1');
    expect(sourceWarehouse.read<String>('warehouse_id'), 'main');
    expect(sourceWarehouse.read<String>('product_id'), 'phase4-plain');
    expect(sourceWarehouse.read<double>('quantity'), 7);
    final cutovers = await db.customSelect(
      '''SELECT store_id, warehouse_id, product_id, cutover_at,
                opening_batch_id, opening_quantity, opening_unit_cost
         FROM unified_batch_cutovers
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: const <Variable<Object>>[
        Variable<String>('store-1'),
        Variable<String>('main'),
        Variable<String>('phase4-plain'),
      ],
    ).get();
    expect(cutovers, hasLength(1));
    expect(cutovers.single.read<String>('store_id'), 'store-1');
    expect(cutovers.single.read<String>('warehouse_id'), 'main');
    expect(cutovers.single.read<String>('product_id'), 'phase4-plain');
    expect(cutovers.single.read<String>('cutover_at'),
        '2026-08-29T01:00:00.000Z');
    expect(cutovers.single.read<double>('opening_quantity'), 7);
    expect(cutovers.single.read<double>('opening_unit_cost'), 2.5);
    final openingBatchId = cutovers.single.read<String>('opening_batch_id');
    expect(openingBatchId, isNotEmpty);
    final batchRows = await db.customSelect(
      '''SELECT batch_id, quantity, reserved_quantity
         FROM inventory_batch_balances
         WHERE store_id = ? AND warehouse_id = ? AND product_id = ?''',
      variables: const <Variable<Object>>[
        Variable<String>('store-1'),
        Variable<String>('main'),
        Variable<String>('phase4-plain'),
      ],
    ).get();
    expect(batchRows, hasLength(1));
    expect(batchRows.single.read<String>('batch_id'), openingBatchId);
    expect(batchRows.single.read<double>('quantity'), 7);
    expect(batchRows.single.read<double>('reserved_quantity'), 0);
    final batchHeaders = await db.customSelect(
      '''SELECT id, initial_quantity, unit_cost, store_id, product_id
         FROM inventory_batches
         WHERE store_id = ? AND product_id = ?''',
      variables: const <Variable<Object>>[
        Variable<String>('store-1'),
        Variable<String>('phase4-plain'),
      ],
    ).get();
    expect(batchHeaders, hasLength(1));
    expect(batchHeaders.single.read<String>('id'), openingBatchId);
    expect(batchHeaders.single.read<double>('initial_quantity'), 7);
    expect(batchHeaders.single.read<double>('unit_cost'), 2.5);
    expect(batchHeaders.single.read<String>('store_id'), 'store-1');
    expect(batchHeaders.single.read<String>('product_id'), 'phase4-plain');
    final qty = await db
        .customSelect(
          "SELECT COALESCE(SUM(quantity), 0) AS qty FROM inventory_batch_balances WHERE store_id = 'store-1' AND warehouse_id = 'main' AND product_id = 'phase4-plain'",
        )
        .getSingle();
    expect((qty.data['qty'] as num).toDouble(), 7);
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
    final pendingAfter = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
    ).getSingle();
    final syncEventsAfter = await db.customSelect(
      'SELECT COUNT(*) AS row_count FROM sync_events',
    ).getSingle();
    expect(
      pendingAfter.read<int>('row_count'),
      pendingBefore.read<int>('row_count'),
    );
    expect(
      syncEventsAfter.read<int>('row_count'),
      syncEventsBefore.read<int>('row_count'),
    );
  });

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
