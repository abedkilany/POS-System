import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _rawId = 'm02-mfg-raw';
const _otherRawId = 'm02-mfg-other-raw';
const _outputId = 'm02-mfg-output';

Future<({AppStore store, BillOfMaterials recipe, Warehouse raw, Warehouse output})> _fixture() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _rawId, name: 'Raw A', code: 'M02-MFG-A', cost: 7, stock: 0,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _otherRawId, name: 'Raw B', code: 'M02-MFG-B', cost: 4, stock: 0,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _outputId, name: 'Finished item', code: 'M02-MFG-F', cost: 0, stock: 0,
  ));
  final recipe = await _makeRecipe(store);
  final raw = await store.inventory.createWarehouse(name: 'M02 manufacturing input');
  final output = await store.inventory.createWarehouse(name: 'M02 manufacturing output');
  await store.sync.ensureLoaded();
  return (store: store, recipe: recipe, raw: raw, output: output);
}

Future<BillOfMaterials> _makeRecipe(AppStore store, {String name = 'Two unit recipe'}) =>
    store.inventory.createBillOfMaterials(
      name: name,
      outputProductId: _outputId,
      outputQuantity: 2,
      components: const [
        BillOfMaterialsLine(productId: _rawId, productName: 'Incorrect label', quantity: 3, unitCost: 999),
      ],
    );

Future<void> _applyReadOnly(AppStore store) => store.security.applySessionUser(
  activeUser: const AppUser(
    id: 'm02-mfg-viewer',
    fullName: 'Manufacturing observer',
    username: 'm02-mfg-viewer',
    passwordHash: '',
    roleId: 'm02-mfg-viewer',
    extraPermissions: {AppPermission.inventoryView},
  ),
  currentRole: 'Manufacturing observer',
  permissions: const {AppPermission.inventoryView},
  rememberLogin: false,
);

Future<void> _applyOperator(AppStore store, AppUser user) => store.security.applySessionUser(
  activeUser: user,
  currentRole: 'Manufacturing operator',
  permissions: const {AppPermission.inventoryManufacturingManage},
  rememberLogin: false,
);

Future<ManufacturingOrder> _readOrder(VentioDriftDatabase db, String id) async {
  final orders = await BusinessSqliteStore.readManufacturingOrders(db);
  return orders.singleWhere((item) => item.id == id);
}

Future<List<QueryRow>> _postedEffects(VentioDriftDatabase db, String id) => db.customSelect(
  '''
  SELECT id FROM stock_movements WHERE reference_id = ?
  UNION ALL
  SELECT id FROM journal_entries WHERE reference_id = ?
  ''',
  variables: [Variable<String>(id), Variable<String>(id)],
).get();

Future<AppStore> _reopen() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
  await LocalDatabaseService.initialize();
  final fresh = AppStore();
  addTearDown(() async {
    await fresh.runtime.prepareForShutdown();
    fresh.dispose();
  });
  await fresh.runtime.initialize(hydrateHeavyData: false);
  await fresh.runtime.ensureHeavyDataLoaded(failOnError: true);
  return fresh;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 recipe edit snapshots catalog cost and durable event after one submission', () async {
    final (:store, :recipe, raw: _, output: _) = await _fixture();
    final db = SqliteMigrationManager.database!;
    final saved = await store.inventory.updateBillOfMaterials(
      id: recipe.id,
      name: 'Four unit recipe',
      outputProductId: _outputId,
      outputQuantity: 4,
      components: const [
        BillOfMaterialsLine(productId: _otherRawId, productName: 'Wrong name', quantity: 5, unitCost: 999),
      ],
    );
    expect(saved.id, recipe.id);
    expect(saved.components.single.productName, 'Raw B');
    expect(saved.components.single.unitCost, 4);
    expect(saved.unitCost, 5);
    final component = await db.customSelect(
      '''
      SELECT product_id, product_name, quantity, unit_cost FROM bill_of_materials_lines
      WHERE bill_of_material_id = ?
      ''',
      variables: [Variable<String>(recipe.id)],
    ).getSingle();
    expect((component.read<String>('product_id'), component.read<String>('product_name'),
        component.read<double>('quantity'), component.read<double>('unit_cost')),
        (_otherRawId, 'Raw B', 5.0, 4.0));
    final event = await db.customSelect(
      '''
      SELECT payload_json FROM sync_events
      WHERE entity_type = 'bill_of_materials' AND entity_id = ? AND operation = 'update'
      ''',
      variables: [Variable<String>(recipe.id)],
    ).getSingle();
    final payload = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
    expect(payload['name'], 'Four unit recipe');
    expect(payload['outputQuantity'], 4);
    final changed = (payload['components'] as List<dynamic>).single as Map<String, dynamic>;
    expect((changed['productId'], changed['quantity'], changed['unitCost']), (_otherRawId, 5, 4));

    final fresh = await _reopen();
    final persisted = fresh.inventory.billsOfMaterials.singleWhere((item) => item.id == recipe.id);
    expect(persisted.name, 'Four unit recipe');
    expect(persisted.components.single.productId, _otherRawId);
    expect(persisted.unitCost, 5);
  });

  test('M02 manufacturing start rejects denied and zero work before staging a durable order', () async {
    final (:store, :recipe, :raw, :output) = await _fixture();
    final db = SqliteMigrationManager.database!;
    final operator = store.security.activeUser!;
    Future<ManufacturingOrder> start(double quantity) => store.inventory.startManufacturingOrder(
      bomId: recipe.id,
      quantity: quantity,
      rawMaterialsWarehouseId: raw.id,
      finishedGoodsWarehouseId: output.id,
      notes: '  staged fixture  ',
    );

    await _applyReadOnly(store);
    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isFalse);
    await expectLater(start(4), throwsStateError);
    await _applyOperator(store, operator);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isTrue);
    await expectLater(start(0), throwsArgumentError);
    expect(await BusinessSqliteStore.readManufacturingOrders(db), isEmpty);
    expect(store.inventory.manufacturingOrders, isEmpty);
    expect(store.sync.changes.where((event) => event.entityType == 'manufacturing_order'), isEmpty);

    final created = await start(4);
    final durable = await _readOrder(db, created.id);
    expect(durable.status, 'in_progress');
    expect(durable.quantity, 4);
    expect(durable.bomId, recipe.id);
    expect(durable.outputProductId, _outputId);
    expect(durable.rawMaterialsWarehouseId, raw.id);
    expect(durable.finishedGoodsWarehouseId, output.id);
    expect(durable.notes, 'staged fixture');
    expect(await _postedEffects(db, created.id), isEmpty);
    final event = store.sync.changes.singleWhere(
      (item) => item.entityType == 'manufacturing_order'
          && item.entityId == created.id && item.operation == 'create',
    );
    expect(event.payload['status'], 'in_progress');
    expect(event.payload['bomId'], recipe.id);
    expect(event.payload['rawMaterialsWarehouseId'], raw.id);
    expect(event.payload['finishedGoodsWarehouseId'], output.id);

    final fresh = await _reopen();
    final persisted = fresh.inventory.manufacturingOrders.singleWhere((row) => row.id == created.id);
    expect(persisted.status, 'in_progress');
    expect(persisted.outputProductId, _outputId);
    expect(persisted.quantity, 4);
  });

  test('M02 an aborted manufacturing start creates no order or event', () async {
    final (:store, :recipe, :raw, :output) = await _fixture();
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_abort_mfg_start
      BEFORE INSERT ON manufacturing_orders
      BEGIN SELECT RAISE(ABORT, 'm02 injected manufacturing start failure'); END
    ''');
    Future<ManufacturingOrder> start() => store.inventory.startManufacturingOrder(
      bomId: recipe.id, quantity: 4,
      rawMaterialsWarehouseId: raw.id, finishedGoodsWarehouseId: output.id,
    );
    try {
      await expectLater(start(), throwsA(predicate<Object>((error) =>
          error.toString().contains('m02 injected manufacturing start failure'))));
      expect(await BusinessSqliteStore.readManufacturingOrders(db), isEmpty);
      expect(store.inventory.manufacturingOrders, isEmpty);
      expect(store.sync.changes.where((event) => event.entityType == 'manufacturing_order'), isEmpty);
      expect(await db.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'manufacturing_order'",
      ).get(), isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER m02_abort_mfg_start');
    }
    final saved = await start();
    expect((await _readOrder(db, saved.id)).status, 'in_progress');
    expect(await _postedEffects(db, saved.id), isEmpty);
  });

  test('M02 open order edit changes recipe and locations without posting inventory', () async {
    final (:store, :recipe, :raw, :output) = await _fixture();
    final db = SqliteMigrationManager.database!;
    final replacement = await _makeRecipe(store, name: 'Revised assembly plan');
    final alternateRaw = await store.inventory.createWarehouse(name: 'M02 alternative raw');
    final alternateOutput = await store.inventory.createWarehouse(name: 'M02 alternative output');
    final order = await store.inventory.startManufacturingOrder(
      bomId: recipe.id, quantity: 2,
      rawMaterialsWarehouseId: raw.id, finishedGoodsWarehouseId: output.id,
    );
    final operator = store.security.activeUser!;
    Future<ManufacturingOrder> edit(double quantity) => store.inventory.updateManufacturingOrder(
      id: order.id, bomId: replacement.id, quantity: quantity,
      rawMaterialsWarehouseId: alternateRaw.id, rawMaterialsWarehouseName: '',
      finishedGoodsWarehouseId: alternateOutput.id, finishedGoodsWarehouseName: '',
      notes: 'Revised draft',
    );

    await _applyReadOnly(store);
    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isFalse);
    await expectLater(edit(5), throwsStateError);
    await _applyOperator(store, operator);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isTrue);
    await expectLater(edit(0), throwsArgumentError);
    expect((await _readOrder(db, order.id)).quantity, 2);
    expect((await _readOrder(db, order.id)).bomId, recipe.id);

    await edit(5);
    final durable = await _readOrder(db, order.id);
    expect(durable.status, 'in_progress');
    expect(durable.bomId, replacement.id);
    expect(durable.bomName, 'Revised assembly plan');
    expect(durable.quantity, 5);
    expect(durable.rawMaterialsWarehouseId, alternateRaw.id);
    expect(durable.rawMaterialsWarehouseName, 'M02 alternative raw');
    expect(durable.finishedGoodsWarehouseId, alternateOutput.id);
    expect(durable.finishedGoodsWarehouseName, 'M02 alternative output');
    expect(await _postedEffects(db, order.id), isEmpty);
    final event = store.sync.changes.singleWhere((item) => item.entityType == 'manufacturing_order'
        && item.entityId == order.id && item.operation == 'update');
    expect(event.payload['bomId'], replacement.id);
    expect(event.payload['quantity'], 5);

    final fresh = await _reopen();
    final reloaded = fresh.inventory.manufacturingOrders.singleWhere((row) => row.id == order.id);
    expect(reloaded.bomId, replacement.id);
    expect(reloaded.quantity, 5);
    expect(reloaded.rawMaterialsWarehouseId, alternateRaw.id);
    expect(reloaded.finishedGoodsWarehouseId, alternateOutput.id);
  });

  test('M02 draft order deletion preserves one tombstone and no accounting effects', () async {
    final (:store, :recipe, :raw, :output) = await _fixture();
    final db = SqliteMigrationManager.database!;
    final order = await store.inventory.startManufacturingOrder(
      bomId: recipe.id, quantity: 1,
      rawMaterialsWarehouseId: raw.id, finishedGoodsWarehouseId: output.id,
    );
    final operator = store.security.activeUser!;
    await _applyReadOnly(store);
    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isFalse);
    await expectLater(store.inventory.deleteManufacturingOrder(order.id), throwsStateError);
    await _applyOperator(store, operator);
    expect(store.security.hasPermission(AppPermission.inventoryManufacturingManage), isTrue);
    expect((await _readOrder(db, order.id)).isDeleted, isFalse);

    await store.inventory.deleteManufacturingOrder(order.id);
    final deleted = await _readOrder(db, order.id);
    await store.inventory.deleteManufacturingOrder(order.id);
    expect(deleted.status, 'in_progress');
    expect(deleted.isDeleted, isTrue);
    expect((await _readOrder(db, order.id)).deletedAt, deleted.deletedAt);
    expect(await _postedEffects(db, order.id), isEmpty);
    final event = store.sync.changes.singleWhere(
      (item) => item.entityType == 'manufacturing_order'
          && item.entityId == order.id && item.operation == 'delete',
    );
    expect(event.payload['id'], order.id);
    expect(event.payload['deletedAt'], isNotEmpty);

    final fresh = await _reopen();
    expect(fresh.inventory.manufacturingOrders.singleWhere((item) => item.id == order.id).isDeleted,
        isTrue);
  });
}
