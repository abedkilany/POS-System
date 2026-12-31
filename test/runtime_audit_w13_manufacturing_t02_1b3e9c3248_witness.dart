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
  test('recipe creation snapshots current component name and hand-calculated cost',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);

    final bom = await _makeBom(store);

    expect(bom.outputProductName, 'Finished good W13');
    expect(bom.components.single.productName, 'Raw material W13');
    expect(bom.components.single.quantity, 3);
    expect(bom.components.single.unitCost, 7);
    // Three raw units at $7 each cost $21. Dividing by the two finished
    // units in the recipe gives $10.50 per finished unit.
    expect(bom.unitCost, 10.5);
    expect(store.inventory.billsOfMaterials.single.id, bom.id);
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloadedBom = restarted.inventory.billsOfMaterials
        .singleWhere((item) => item.id == bom.id);
    expect(reloadedBom.unitCost, 10.5);
    expect(reloadedBom.components.single.productName, 'Raw material W13');
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'bill_of_materials' AND entity_id = ? AND operation = 'create'",
        <Variable<Object>>[Variable<String>(bom.id)],
      ),
      1,
    );
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, product_name, quantity, unit_cost '
      'FROM bill_of_materials_lines WHERE bill_of_material_id = ?',
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).getSingle();
    expect(persisted.data['product_id'], _rawId);
    expect(persisted.data['product_name'], 'Raw material W13');
    expect(persisted.data['quantity'], 3);
    expect(persisted.data['unit_cost'], 7);

    final persistedBomCountBeforeEstimate = await _rowCount(
      'bill_of_materials',
      'id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
    );
    final estimate = await store.inventory.estimateBillOfMaterialsSnapshot(bom);
    expect(estimate.unitCost, 10.5);
    expect(bom.components.single.unitCost, 7);
    expect(
      await _rowCount(
        'bill_of_materials',
        'id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
      ),
      persistedBomCountBeforeEstimate,
    );
    final zeroOutput = bom.copyWith(outputQuantity: 0);
    expect(await store.inventory.estimateBillOfMaterialsUnitCost(zeroOutput), 0);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-cost-viewer',
        fullName: 'W13 Cost Viewer',
        username: 'w13-cost-viewer',
        passwordHash: '',
        roleId: 'w13-cost-reader',
      ),
      currentRole: 'w13-cost-reader',
      permissions: <String>{},
      rememberLogin: false,
    );
    expect(await store.inventory.estimateBillOfMaterialsUnitCost(bom), 10.5);
  });

  // AUD-T01C-W13-MFG-001-PERMISSIONS
  // AUD-T01C-W13-MFG-002-PERMISSIONS
  // AUD-T01C-W13-MFG-002-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-003-PERMISSIONS
  test('recipe edits and deletion enforce permission and reject invalid boundaries',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final before = bom.toJson();

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-create-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-create-viewer',
        passwordHash: '',
        roleId: 'w13-create-read-only',
      ),
      currentRole: 'w13-create-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.createBillOfMaterials(
        name: 'Denied recipe create',
        outputProductId: _outputId,
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(productId: _rawId, productName: '', quantity: 1),
        ],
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
      store.inventory.updateBillOfMaterials(
        id: bom.id,
        name: 'W13 invalid recipe',
        outputProductId: _outputId,
        outputQuantity: 0,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(productId: _rawId, productName: '', quantity: 3),
        ],
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.inventory.updateBillOfMaterials(
        id: bom.id,
        name: 'W13 invalid component',
        outputProductId: _outputId,
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(productId: _rawId, productName: '', quantity: 0),
        ],
      ),
      throwsArgumentError,
    );
    expect(store.inventory.billsOfMaterials.single.toJson(), before);

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-viewer',
        passwordHash: '',
        roleId: 'w13-read-only',
      ),
      currentRole: 'w13-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.updateBillOfMaterials(
        id: bom.id,
        name: 'Denied recipe edit',
        outputProductId: _outputId,
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(productId: _rawId, productName: '', quantity: 3),
        ],
      ),
      throwsStateError,
    );
    await expectLater(store.inventory.deleteBillOfMaterials(bom.id),
        throwsStateError);
    expect(store.inventory.billsOfMaterials.single.toJson(), before);
    expect(
      await _rowCount(
        'bill_of_materials',
        'id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
      ),
      1,
    );
  });

  // AUD-T01C-W13-MFG-001-CONCURRENCY pins distinct concurrent recipe commits.
  test('two concurrent recipe writes persist separately and recalculate components from products',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw2 = support.phase5Product(
      id: 'w13-raw-second',
      code: 'W13-RAW-2',
      name: 'Second raw material',
      stock: 0,
      cost: 4,
    );
    await store.catalog.addOrUpdateProduct(raw2);

    final results = await Future.wait(<Future<BillOfMaterials>>[
      _makeBom(store, name: 'W13 concurrent A'),
      store.inventory.createBillOfMaterials(
        name: 'W13 concurrent B',
        outputProductId: _outputId,
        outputQuantity: 4,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'w13-raw-second',
            productName: 'stale name',
            quantity: 5,
            unitCost: 900,
          ),
        ],
      ),
    ]);

    expect(results.map((bom) => bom.id).toSet(), hasLength(2));
    expect(results.map((bom) => bom.name).toSet(),
        {'W13 concurrent A', 'W13 concurrent B'});
    final byName = {for (final bom in results) bom.name: bom};
    expect(byName['W13 concurrent A']!.components.single.lineCost, 21);
    expect(byName['W13 concurrent B']!.components.single.lineCost, 20);
    expect(byName['W13 concurrent B']!.unitCost, 5);
    expect(
      await _rowCount(
        'bill_of_materials',
        "name IN ('W13 concurrent A', 'W13 concurrent B') AND deleted_at = ''",
        const <Variable<Object>>[],
      ),
      2,
    );
  });

  // AUD-T01C-W13-MFG-002-CALCULATION
  // AUD-T01C-W13-MFG-002-RESTART
  // AUD-T01C-W13-MFG-002-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-002-SYNC
  test('editing a recipe recalculates a new component cost from the current catalog row',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final newRaw = support.phase5Product(
      id: 'w13-edited-raw',
      code: 'W13-EDIT-RAW',
      name: 'Edited raw material',
      stock: 0,
      cost: 4,
    );
    await store.catalog.addOrUpdateProduct(newRaw);
    final bom = await _makeBom(store);

    final updated = await store.inventory.updateBillOfMaterials(
      id: bom.id,
      name: 'W13 revised recipe',
      outputProductId: _outputId,
      outputQuantity: 4,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w13-edited-raw',
          productName: 'untrusted incoming name',
          quantity: 5,
          unitCost: 1000,
        ),
      ],
    );

    // Five units from the seeded $4 catalog snapshot cost $20; spread over
    // four output units, the revised recipe is $5 per output unit.
    expect(updated.components.single.productName, 'Edited raw material');
    expect(updated.components.single.quantity, 5);
    expect(updated.components.single.unitCost, 4);
    expect(updated.unitCost, 5);
    final line = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, quantity, unit_cost FROM bill_of_materials_lines '
      'WHERE bill_of_material_id = ?',
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).getSingle();
    expect(line.data['product_id'], 'w13-edited-raw');
    expect(line.data['quantity'], 5);
    expect(line.data['unit_cost'], 4);
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloadedBom = restarted.inventory.billsOfMaterials
        .singleWhere((item) => item.id == bom.id);
    expect(reloadedBom.name, 'W13 revised recipe');
    expect(reloadedBom.components.single.productId, 'w13-edited-raw');
    expect(reloadedBom.unitCost, 5);
    await restarted.security.applySessionUser(
      activeUser: const AppUser(id: 'w13-restart-admin', fullName: 'W13 Admin', username: 'w13-restart-admin', passwordHash: '', roleId: 'Admin'),
      currentRole: 'Admin',
      permissions: Set<String>.from(AppPermission.all),
      rememberLogin: false,
    );
    final replay = await restarted.inventory.updateBillOfMaterials(
      id: bom.id,
      name: 'W13 revised recipe',
      outputProductId: _outputId,
      outputQuantity: 4,
      components: const <BillOfMaterialsLine>[
        BillOfMaterialsLine(
          productId: 'w13-edited-raw',
          productName: 'retry metadata',
          quantity: 5,
          unitCost: 999,
        ),
      ],
    );
    expect(replay.id, bom.id);
    expect(restarted.inventory.billsOfMaterials.where((item) => item.id == bom.id), hasLength(1));
    expect(replay.components.single.productName, 'Edited raw material');
    expect(replay.unitCost, 5);
    final updateEventCount = await _rowCount(
      'sync_events',
      "entity_type = 'bill_of_materials' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(bom.id)],
    );
    expect(updateEventCount, 2,
        reason: 'each identical owner call currently appends an update event');
    final latestUpdate = await SqliteMigrationManager.database!.customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'bill_of_materials' AND entity_id = ? "
      "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).getSingle();
    final latestPayload =
        jsonDecode(latestUpdate.read<String>('payload_json'))
            as Map<String, dynamic>;
    expect(latestPayload['id'], bom.id);
    expect(latestPayload['name'], 'W13 revised recipe');
    expect(latestPayload['outputQuantity'], 4);
    final payloadComponents =
        (latestPayload['components'] as List<dynamic>).cast<Map>();
    expect(payloadComponents.single['productId'], 'w13-edited-raw');
    expect(payloadComponents.single['quantity'], 5);
  });

  // AUD-T01C-W13-MFG-002-CONCURRENCY checks independent recipe edits in parallel.
  test('concurrent recipe edits preserve both independent component snapshots',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w13-concurrent-raw-a',
        code: 'W13-CR-A',
        name: 'Concurrent raw A',
        stock: 0,
        cost: 2,
      ),
    );
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w13-concurrent-raw-b',
        code: 'W13-CR-B',
        name: 'Concurrent raw B',
        stock: 0,
        cost: 6,
      ),
    );
    final first = await _makeBom(store, name: 'W13 concurrent edit A');
    final second = await _makeBom(store, name: 'W13 concurrent edit B');
    final updated = await Future.wait(<Future<BillOfMaterials>>[
      store.inventory.updateBillOfMaterials(
        id: first.id,
        name: first.name,
        outputProductId: _outputId,
        outputQuantity: 2,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'w13-concurrent-raw-a',
            productName: '',
            quantity: 3,
          ),
        ],
      ),
      store.inventory.updateBillOfMaterials(
        id: second.id,
        name: second.name,
        outputProductId: _outputId,
        outputQuantity: 4,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'w13-concurrent-raw-b',
            productName: '',
            quantity: 5,
          ),
        ],
      ),
    ]);
    expect(updated.map((item) => item.id).toSet(), {first.id, second.id});
    expect(updated.map((item) => item.components.single.productId).toSet(),
        {'w13-concurrent-raw-a', 'w13-concurrent-raw-b'});
    expect(
      await _rowCount(
        'bill_of_materials_lines',
        "product_id IN ('w13-concurrent-raw-a', 'w13-concurrent-raw-b')",
        const <Variable<Object>>[],
      ),
      2,
    );
  });

  // AUD-T01C-W13-MFG-002-FAILURE_ATOMICITY
  test('a recipe line write failure rolls back both the recipe and its prior component rows',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'w13-update-fail-raw',
        code: 'W13-UPDATE-FAIL',
        name: 'Failure target raw',
        stock: 0,
        cost: 9,
      ),
    );
    final bom = await _makeBom(store);
    final before = bom.toJson();
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_recipe_line
      BEFORE INSERT ON bill_of_materials_lines
      WHEN NEW.product_id = 'w13-update-fail-raw'
      BEGIN SELECT RAISE(ABORT, 'W13 injected recipe line failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.updateBillOfMaterials(
          id: bom.id,
          name: 'W13 failed update',
          outputProductId: _outputId,
          outputQuantity: 4,
          components: const <BillOfMaterialsLine>[
            BillOfMaterialsLine(
              productId: 'w13-update-fail-raw',
              productName: '',
              quantity: 5,
            ),
          ],
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected recipe line failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_recipe_line');
    }
    expect(store.inventory.billsOfMaterials.single.toJson(), before);
    final line = await db.customSelect(
      'SELECT product_id, quantity, unit_cost FROM bill_of_materials_lines '
      'WHERE bill_of_material_id = ?',
      variables: <Variable<Object>>[Variable<String>(bom.id)],
    ).getSingle();
    expect(line.data['product_id'], _rawId);
    expect(line.data['quantity'], 3);
    expect(line.data['unit_cost'], 7);
  });

  // AUD-T01C-W13-MFG-003-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-003-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-003-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-003-RESTART
  // AUD-T01C-W13-MFG-003-CONCURRENCY
  // AUD-T01C-W13-MFG-003-SYNC check an idempotent tombstone and the delete event.
  test('deleting a recipe twice leaves one durable tombstone and one event',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    await store.inventory.deleteBillOfMaterials('w13-missing-bom-id');
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_recipe_delete
      BEFORE INSERT ON bill_of_materials
      WHEN NEW.id = '${bom.id}' AND NEW.deleted_at <> ''
      BEGIN SELECT RAISE(ABORT, 'W13 injected recipe delete failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.deleteBillOfMaterials(bom.id),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected recipe delete failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_recipe_delete');
    }
    expect(store.inventory.billsOfMaterials.single.isDeleted, isFalse);
    expect(await _rowCount(
      'bill_of_materials',
      'id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
    ), 1);

    await Future.wait(<Future<void>>[
      store.inventory.deleteBillOfMaterials(bom.id),
      store.inventory.deleteBillOfMaterials(bom.id),
    ]);
    final deleted = store.inventory.billsOfMaterials.single;
    await store.inventory.deleteBillOfMaterials(bom.id);

    expect(deleted.isDeleted, isTrue);
    expect(store.inventory.billsOfMaterials.single.deletedAt, deleted.deletedAt);
    expect(
      await _rowCount(
        'bill_of_materials',
        'id = ? AND deleted_at <> ?',
        <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
      ),
      1,
    );
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'bill_of_materials' AND entity_id = ? AND operation = 'delete'",
        <Variable<Object>>[Variable<String>(bom.id)],
      ),
      1,
    );
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(restarted.inventory.billsOfMaterials
        .singleWhere((item) => item.id == bom.id).isDeleted, isTrue);
  });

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
  test('manufacturing start rejects bad quantities, denies unauthorized users, and persists valid order',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 finished');

    await expectLater(
      store.inventory.startManufacturingOrder(bomId: bom.id, quantity: 0),
      throwsArgumentError,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-order-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-order-viewer',
        passwordHash: '',
        roleId: 'w13-order-read-only',
      ),
      currentRole: 'w13-order-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(
      store.inventory.startManufacturingOrder(bomId: bom.id, quantity: 4),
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
      CREATE TEMP TRIGGER w13_reject_order_start
      BEFORE INSERT ON manufacturing_orders
      WHEN NEW.bom_id = '${bom.id}' AND NEW.status = 'in_progress'
      BEGIN SELECT RAISE(ABORT, 'W13 injected order-start failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.startManufacturingOrder(
          bomId: bom.id,
          quantity: 4,
          rawMaterialsWarehouseId: raw.id,
          finishedGoodsWarehouseId: finished.id,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected order-start failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_order_start');
    }
    expect(await _rowCount(
      'manufacturing_orders',
      'bom_id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(bom.id), const Variable<String>('')],
    ), 0);
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 4,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
      notes: '  staged order  ',
    );
    expect(order.status, 'in_progress');
    expect(order.quantity, 4);
    expect(order.rawMaterialsWarehouseId, raw.id);
    expect(order.finishedGoodsWarehouseId, finished.id);
    expect(order.notes, 'staged order');
    expect(await _rowCount(
      'stock_movements',
      'reference_id = ? AND deleted_at = ?',
      <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
    ), 0);
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloadedOrder = restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id);
    expect(reloadedOrder.status, 'in_progress');
    expect(reloadedOrder.quantity, 4);
    final startExport = jsonDecode(store.sync.exportChangesJson()) as Map;
    final startEvents = (startExport['changes'] as List)
        .whereType<Map>()
        .where((change) =>
            change['entityType'] == 'manufacturing_order' &&
            change['entityId'] == order.id &&
            change['operation'] == 'create')
        .toList();
    expect(startEvents, hasLength(1));
    final startPayload = startEvents.single['payload'] as Map;
    expect(startPayload['bomId'], bom.id);
    expect(startPayload['quantity'], 4);
    expect(startPayload['status'], 'in_progress');
    expect(
      await _rowCount(
        'manufacturing_orders',
        'id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
      ),
      1,
    );
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'create'",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );
    await store.inventory.deleteManufacturingOrder(order.id);
    final reversedStart = await db.customSelect(
      'SELECT deleted_at, status, quantity FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(reversedStart.data['deleted_at'], isNotEmpty);
    expect(reversedStart.data['status'], 'in_progress');
    expect(reversedStart.read<double>('quantity'), 4);
    expect(
      await _rowCount(
        'stock_movements',
        'reference_id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
      ),
      0,
    );
    final startAndDeleteExport =
        jsonDecode(store.sync.exportChangesJson()) as Map;
    final startAndDeleteEvents = (startAndDeleteExport['changes'] as List)
        .whereType<Map>()
        .where((change) => change['entityId'] == order.id)
        .toList();
    expect(
      startAndDeleteEvents.map((change) => change['operation']),
      containsAll(<String>['create', 'delete']),
    );
  });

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
  test('a rejected open-order update leaves cache and memory outbox ahead of SQLite',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 failure raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 failure output');
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 2,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final db = SqliteMigrationManager.database!;
    final persistedUpdateEventsBefore = await _rowCount(
      'sync_events',
      "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(order.id)],
    );
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_open_order_edit
      BEFORE INSERT ON manufacturing_orders
      WHEN NEW.id = '${order.id}' AND NEW.quantity = 7
      BEGIN SELECT RAISE(ABORT, 'W13 injected order edit failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.updateManufacturingOrder(
          id: order.id,
          bomId: bom.id,
          quantity: 7,
          rawMaterialsWarehouseId: raw.id,
          rawMaterialsWarehouseName: raw.name,
          finishedGoodsWarehouseId: finished.id,
          finishedGoodsWarehouseName: finished.name,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected order edit failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_open_order_edit');
    }
    final persisted = await db.customSelect(
      'SELECT quantity FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(persisted.data['quantity'], 2);
    expect(
      store.inventory.manufacturingOrders
          .singleWhere((item) => item.id == order.id)
          .quantity,
      7,
    );
    final cachedUpdate = store.sync.changes.singleWhere(
      (change) =>
          change.entityType == 'manufacturing_order' &&
          change.entityId == order.id &&
          change.operation == 'update',
    );
    expect(cachedUpdate.payload['quantity'], 7);
    final persistedUpdateEventsAfter = await _rowCount(
      'sync_events',
      "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'update'",
      <Variable<Object>>[Variable<String>(order.id)],
    );
    expect(persistedUpdateEventsAfter, persistedUpdateEventsBefore);
  });

  // AUD-T01C-W13-MFG-007-PERMISSIONS
  // AUD-T01C-W13-MFG-007-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-007-CONCURRENCY
  // AUD-T01C-W13-MFG-007-FAILURE_ATOMICITY
  // AUD-T01C-W13-MFG-007-SYNC validate tombstones and retained posted orders.
  // AUD-T01C-W13-MFG-007-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-007-RESTART
  test('open order delete is idempotent and completed order is retained for audit',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final bom = await _makeBom(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 raw delete');
    final finished = await store.inventory.createWarehouse(name: 'W13 finished delete');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 5,
      reason: 'W13 completed-order retention fixture',
    );
    final db = SqliteMigrationManager.database!;
    const missingOrderId = 'w13-missing-order-id';
    final ordersBeforeMissingDelete = await _rowCount(
      'manufacturing_orders',
      'deleted_at = ?',
      <Variable<Object>>[const Variable<String>('')],
    );
    final cachedOrdersBeforeMissingDelete =
        store.inventory.manufacturingOrders.map((item) => item.id).toList();
    await store.inventory.deleteManufacturingOrder(missingOrderId);
    expect(
      await _rowCount(
        'manufacturing_orders',
        'deleted_at = ?',
        <Variable<Object>>[const Variable<String>('')],
      ),
      ordersBeforeMissingDelete,
    );
    expect(
      store.inventory.manufacturingOrders.map((item) => item.id).toList(),
      cachedOrdersBeforeMissingDelete,
    );
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ?",
        <Variable<Object>>[const Variable<String>(missingOrderId)],
      ),
      0,
    );
    final missingExport = jsonDecode(store.sync.exportChangesJson()) as Map;
    expect(
      (missingExport['changes'] as List)
          .whereType<Map>()
          .where((change) => change['entityId'] == missingOrderId),
      isEmpty,
    );
    final open = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-delete-viewer',
        fullName: 'W13 Viewer',
        username: 'w13-delete-viewer',
        passwordHash: '',
        roleId: 'w13-delete-read-only',
      ),
      currentRole: 'w13-delete-read-only',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(store.inventory.deleteManufacturingOrder(open.id),
        throwsStateError);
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
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_order_delete
      BEFORE INSERT ON manufacturing_orders
      WHEN NEW.id = '${open.id}' AND NEW.deleted_at <> ''
      BEGIN SELECT RAISE(ABORT, 'W13 injected order delete failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.deleteManufacturingOrder(open.id),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected order delete failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_order_delete');
    }
    expect(
      store.inventory.manufacturingOrders
          .singleWhere((item) => item.id == open.id)
          .isDeleted,
      isFalse,
    );
    final unchangedAfterFailedDelete = await db.customSelect(
      'SELECT deleted_at, status, quantity FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(open.id)],
    ).getSingle();
    expect(unchangedAfterFailedDelete.data['deleted_at'], '');
    expect(unchangedAfterFailedDelete.data['status'], 'in_progress');
    expect(unchangedAfterFailedDelete.read<double>('quantity'), 1);
    final afterFailedDelete = jsonDecode(store.sync.exportChangesJson()) as Map;
    expect(
      (afterFailedDelete['changes'] as List)
          .whereType<Map>()
          .where((change) =>
              change['entityType'] == 'manufacturing_order' &&
              change['entityId'] == open.id &&
              change['operation'] == 'delete'),
      isEmpty,
    );
    await Future.wait(<Future<void>>[
      store.inventory.deleteManufacturingOrder(open.id),
      store.inventory.deleteManufacturingOrder(open.id),
    ]);
    final tombstone = store.inventory.manufacturingOrders
        .singleWhere((item) => item.id == open.id);
    await store.inventory.deleteManufacturingOrder(open.id);
    expect(tombstone.isDeleted, isTrue);
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    expect(restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == open.id).isDeleted, isTrue);
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'delete'",
        <Variable<Object>>[Variable<String>(open.id)],
      ),
      1,
    );
    final deleteExport = jsonDecode(store.sync.exportChangesJson()) as Map;
    final deleteEvents = (deleteExport['changes'] as List)
        .whereType<Map>()
        .where((change) =>
            change['entityType'] == 'manufacturing_order' &&
            change['entityId'] == open.id &&
            change['operation'] == 'delete')
        .toList();
    expect(deleteEvents, isNotEmpty);
    final deletePayload = deleteEvents.last['payload'] as Map;
    expect(deletePayload['id'], open.id);
    expect(deletePayload['deletedAt'], isNotEmpty);

    final singleDeleteOrder = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
      notes: 'single-delete-sync-envelope',
    );
    await store.inventory.deleteManufacturingOrder(singleDeleteOrder.id);
    final singleDeleted = store.inventory.manufacturingOrders
        .singleWhere((item) => item.id == singleDeleteOrder.id);
    final singleDeleteExport = jsonDecode(store.sync.exportChangesJson()) as Map;
    final singleDeleteEvents = (singleDeleteExport['changes'] as List)
        .whereType<Map>()
        .where((change) =>
            change['entityType'] == 'manufacturing_order' &&
            change['entityId'] == singleDeleteOrder.id &&
            change['operation'] == 'delete')
        .toList();
    expect(singleDeleteEvents, hasLength(1));
    final singleDeletePayload = singleDeleteEvents.single['payload'] as Map;
    expect(singleDeletePayload['id'], singleDeleteOrder.id);
    expect(
      singleDeletePayload['deletedAt'],
      singleDeleted.deletedAt!.toIso8601String(),
    );
    final durableSingleTombstone = await db.customSelect(
      'SELECT deleted_at FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(singleDeleteOrder.id)],
    ).getSingle();
    expect(
      durableSingleTombstone.data['deleted_at'],
      singleDeleted.deletedAt!.toIso8601String(),
    );

    final another = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final completed = await store.inventory.finishManufacturingOrder(
      orderId: another.id,
      actualQuantity: 1,
    );
    await expectLater(
      store.inventory.deleteManufacturingOrder(completed.id),
      throwsStateError,
    );
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT status, deleted_at FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(completed.id)],
    ).getSingle();
    expect(persisted.data['status'], 'completed');
    expect(persisted.data['deleted_at'], '');
  });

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
  test('editing a completed order replaces its posted production with the requested quantity',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 edit raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 edit finished');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 20,
      reason: 'Known starting inventory for completed-order edit',
    );
    final bom = await _makeBom(store, outputQuantity: 2, componentQuantity: 3);
    final original = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 2,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final completed = await store.inventory.finishManufacturingOrder(
      orderId: original.id,
      actualQuantity: 2,
    );
    final edited = await store.inventory.editCompletedManufacturingOrder(
      orderId: completed.id,
      expectedVersion: completed.version,
      bomId: bom.id,
      quantity: 4,
      rawMaterialsWarehouseId: raw.id,
      rawMaterialsWarehouseName: raw.name,
      finishedGoodsWarehouseId: finished.id,
      finishedGoodsWarehouseName: finished.name,
      notes: 'Revised production quantity',
    );

    // Four finished units are two recipe runs. Each run consumes three raw
    // units, so 6 × $7 = $42 and the output unit cost is $10.50. Replacing
    // the original two-unit posting leaves 14 raw and 4 finished units.
    expect(edited.id, completed.id);
    expect(edited.status, 'completed');
    expect(edited.quantity, 4);
    expect(edited.version, completed.version + 1);
    expect(edited.totalMaterialCost, 42);
    expect(edited.actualUnitCost, 10.5);
    final persistedEdit = await SqliteMigrationManager.database!.customSelect(
      'SELECT status, version, quantity, total_material_cost, actual_unit_cost '
      'FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(completed.id)],
    ).getSingle();
    expect(persistedEdit.data['status'], 'completed');
    expect(persistedEdit.data['version'], edited.version);
    expect(persistedEdit.data['quantity'], 4);
    expect(persistedEdit.data['total_material_cost'], 42);
    expect(persistedEdit.data['actual_unit_cost'], 10.5);
    final restarted = AppStore();
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    final reloadedEdit = restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == completed.id);
    expect(reloadedEdit.version, edited.version);
    expect(reloadedEdit.quantity, 4);
    expect(reloadedEdit.actualUnitCost, 10.5);
    expect(await store.inventory.stockForWarehouse(_rawId, raw.id), 14);
    expect(await store.inventory.stockForWarehouse(_outputId, finished.id), 4);
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'edit_completed'",
        <Variable<Object>>[Variable<String>(completed.id)],
      ),
      1,
    );
  });

  // AUD-T01C-W13-MFG-009-INVALID_BOUNDARY
  // AUD-T01C-W13-MFG-009-PERMISSIONS
  // AUD-T01C-W13-MFG-009-FAILURE_ATOMICITY
  test('completed-order edit rejects invalid and unauthorized changes and rolls back injected storage failure',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 guarded raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 guarded output');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 12,
      reason: 'Known inventory for guarded edit',
    );
    final bom = await _makeBom(store);
    final started = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final completed = await store.inventory.finishManufacturingOrder(
      orderId: started.id,
      actualQuantity: 1,
    );
    Future<ManufacturingOrder> edit(double quantity) =>
        store.inventory.editCompletedManufacturingOrder(
          orderId: completed.id,
          expectedVersion: completed.version,
          bomId: bom.id,
          quantity: quantity,
          rawMaterialsWarehouseId: raw.id,
          rawMaterialsWarehouseName: raw.name,
          finishedGoodsWarehouseId: finished.id,
          finishedGoodsWarehouseName: finished.name,
        );

    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w13-edit-viewer',
        fullName: 'W13 Edit Viewer',
        username: 'w13-edit-viewer',
        passwordHash: '',
        roleId: 'w13-edit-viewer',
      ),
      currentRole: 'w13-edit-viewer',
      permissions: <String>{},
      rememberLogin: false,
    );
    await expectLater(edit(2), throwsStateError);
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
    await expectLater(edit(0), throwsArgumentError);

    final db = SqliteMigrationManager.database!;
    final reversalGroup = '${completed.id}:manufacturing_edit_reverse:v${completed.version + 1}';
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_completed_edit_reversal
      BEFORE INSERT ON stock_movements
      WHEN NEW.movement_group_id = '$reversalGroup'
      BEGIN SELECT RAISE(ABORT, 'W13 injected completed-edit failure'); END
      ''');
    try {
      await expectLater(
        edit(2),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected completed-edit failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_completed_edit_reversal');
    }
    final persisted = await db.customSelect(
      'SELECT status, version, quantity FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(completed.id)],
    ).getSingle();
    expect(persisted.data['status'], 'completed');
    expect(persisted.data['version'], completed.version);
    expect(persisted.data['quantity'], completed.quantity);
    expect(await store.inventory.stockForWarehouse(_rawId, raw.id), 9);
    expect(await store.inventory.stockForWarehouse(_outputId, finished.id), 1);
  });

  // AUD-T01C-W13-MFG-009-RETRY_IDEMPOTENCY
  // AUD-T01C-W13-MFG-009-CONCURRENCY
  // AUD-T01C-W13-MFG-009-REVERSAL
  test('concurrent completed-order edits commit once and stale retries cannot repost reversed movements',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 race raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 race output');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 20,
      reason: 'Known inventory for edit race',
    );
    final bom = await _makeBom(store);
    final started = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 1,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final completed = await store.inventory.finishManufacturingOrder(
      orderId: started.id,
      actualQuantity: 1,
    );
    Future<ManufacturingOrder> edit(double quantity) =>
        store.inventory.editCompletedManufacturingOrder(
          orderId: completed.id,
          expectedVersion: completed.version,
          bomId: bom.id,
          quantity: quantity,
          rawMaterialsWarehouseId: raw.id,
          rawMaterialsWarehouseName: raw.name,
          finishedGoodsWarehouseId: finished.id,
          finishedGoodsWarehouseName: finished.name,
        );
    await expectLater(
      Future.wait(<Future<ManufacturingOrder>>[edit(2), edit(3)]),
      throwsStateError,
    );
    final winner = store.inventory.manufacturingOrders
        .singleWhere((order) => order.id == completed.id);
    expect(winner.version, completed.version + 1);
    expect(<double>{2, 3}, contains(winner.quantity));
    final stockBeforeRetry = await store.inventory.stockForWarehouse(_rawId, raw.id);
    final outputBeforeRetry =
        await store.inventory.stockForWarehouse(_outputId, finished.id);
    await expectLater(edit(4), throwsStateError);
    expect(await store.inventory.stockForWarehouse(_rawId, raw.id), stockBeforeRetry);
    expect(await store.inventory.stockForWarehouse(_outputId, finished.id), outputBeforeRetry);
    expect(
      await _rowCount(
        'stock_movements',
        'reversal_of_movement_id <> ? AND reference_id = ? AND movement_type = ?',
        <Variable<Object>>[
          const Variable<String>(''),
          Variable<String>(completed.id),
          const Variable<String>('manufacturing_produce'),
        ],
      ),
      greaterThanOrEqualTo(1),
    );
  });

  // Completion failure rollback is behavior coverage beyond W13 exact assigned claims.
  test('completion database failure rolls back inventory and retry posts one durable completion event',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await _seedProducts(store);
    final raw = await store.inventory.createWarehouse(name: 'W13 atomic raw');
    final finished = await store.inventory.createWarehouse(name: 'W13 atomic output');
    await store.inventory.adjustStock(
      productId: _rawId,
      warehouseId: raw.id,
      quantityDelta: 10,
      reason: 'Known inventory for completion rollback',
    );
    final bom = await _makeBom(store, outputQuantity: 2, componentQuantity: 3);
    final order = await store.inventory.startManufacturingOrder(
      bomId: bom.id,
      quantity: 2,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: finished.id,
    );
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER w13_reject_manufacturing_output
      BEFORE INSERT ON stock_movements
      WHEN NEW.reference_id = '${order.id}' AND NEW.movement_type = 'manufacturing_produce'
      BEGIN SELECT RAISE(ABORT, 'W13 injected completion failure'); END
      ''');
    try {
      await expectLater(
        store.inventory.finishManufacturingOrder(
          orderId: order.id,
          actualQuantity: 2,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('W13 injected completion failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER w13_reject_manufacturing_output');
    }
    final rolledBackOrder = await db.customSelect(
      'SELECT status FROM manufacturing_orders WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(order.id)],
    ).getSingle();
    expect(rolledBackOrder.data['status'], 'in_progress');
    expect(await store.inventory.stockForWarehouse(_rawId, raw.id), 10);
    expect(await store.inventory.stockForWarehouse(_outputId, finished.id), 0);
    expect(
      await _rowCount(
        'stock_movements',
        'reference_id = ? AND deleted_at = ?',
        <Variable<Object>>[Variable<String>(order.id), const Variable<String>('')],
      ),
      0,
    );

    final completed = await store.inventory.finishManufacturingOrder(
      orderId: order.id,
      actualQuantity: 2,
    );
    expect(completed.status, 'completed');
    expect(await store.inventory.stockForWarehouse(_rawId, raw.id), 7);
    expect(await store.inventory.stockForWarehouse(_outputId, finished.id), 2);
    expect(
      await _rowCount(
        'sync_events',
        "entity_type = 'manufacturing_order' AND entity_id = ? AND operation = 'complete'",
        <Variable<Object>>[Variable<String>(order.id)],
      ),
      1,
    );
    final restarted = await _reopenManufacturingStore();
    final reloadedCompletion = restarted.inventory.manufacturingOrders
        .singleWhere((item) => item.id == order.id);
    expect(reloadedCompletion.status, 'completed');
    expect(reloadedCompletion.actualUnitCost, 10.5);
    expect(await restarted.inventory.stockForWarehouse(_rawId, raw.id), 7);
    expect(await restarted.inventory.stockForWarehouse(_outputId, finished.id), 2);
  });
}
