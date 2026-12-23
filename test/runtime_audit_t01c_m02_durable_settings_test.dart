import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _branch = OrganizationBranch(
  id: 'm02-branch-to-edit',
  name: 'Cedar office',
  code: 'CEDAR',
  address: '8 Old Road',
  phone: '555-085',
);
const _otherBranch = OrganizationBranch(
  id: 'm02-control-branch',
  name: 'Maple office',
  code: 'MAPLE',
  address: '17 Cedar Road',
  phone: '555-017',
);
const _reader = AppUser(
  id: 'm02-settings-reader',
  fullName: 'Read-only operator',
  username: 'm02-settings-reader',
  passwordHash: '',
  roleId: 'm02-settings-reader',
  extraPermissions: {AppPermission.settingsView, AppPermission.inventoryView},
);
const _editedBranch = <String, dynamic>{
  'id': 'm02-branch-to-edit',
  'name': 'Cedar logistics office',
  'code': 'LOG-CEDAR',
  'address': '11 Oak Road',
  'phone': '555-011',
  'isActive': true,
};
const _controlBranch = <String, dynamic>{
  'id': 'm02-control-branch',
  'name': 'Maple office',
  'code': 'MAPLE',
  'address': '17 Cedar Road',
  'phone': '555-017',
  'isActive': true,
};

Future<StoreProfile> _saveStartingBranches(AppStore store) async {
  final profile = store.runtime.profile.copyWith(
    branches: const [_branch, _otherBranch],
  );
  await store.runtime.updateStoreProfile(profile);
  return profile;
}

StoreProfile _editExistingBranch(StoreProfile original) {
  final updated = original.branches.firstWhere((branch) => branch.id == _branch.id);
  return original.copyWith(
    branches: [
      for (final branch in original.branches)
        if (branch.id != _branch.id) branch,
      updated.copyWith(
        name: 'Cedar logistics office',
        code: 'LOG-CEDAR',
        address: '11 Oak Road',
        phone: '555-011',
      ),
    ],
  );
}

Future<List<QueryRow>> _profileEvents(VentioDriftDatabase db) => db.customSelect(
  '''
  SELECT id, payload_json FROM sync_events
  WHERE entity_type = 'store_profile' AND entity_id = 'store' AND operation = 'update'
  ''',
).get();

Future<String> _storedProfile(VentioDriftDatabase db) async {
  final row = await db.customSelect(
    "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
  ).getSingle();
  return row.read<String>('value');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 exact branch edit preserves the sibling and persists through a cold reopen', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final original = await _saveStartingBranches(store);
    final beforeIds = (await _profileEvents(db)).map((row) => row.read<String>('id')).toSet();

    await store.runtime.updateStoreProfile(_editExistingBranch(original));
    final after = jsonDecode(await _storedProfile(db)) as Map<String, dynamic>;
    expect(after['branches'], unorderedEquals([_editedBranch, _controlBranch]));
    final event = (await _profileEvents(db)).singleWhere(
      (row) => !beforeIds.contains(row.read<String>('id')),
    );
    final payload = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
    expect(payload['branches'], unorderedEquals([_editedBranch, _controlBranch]));

    await support.shutdownPhase5SqliteStoreForTesting();
    final reopened = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(reopened.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);
    expect(
      restarted.runtime.profile.branches.map((branch) => branch.toJson()),
      unorderedEquals([_editedBranch, _controlBranch]),
    );
  });

  test('M02 settings reader cannot change an existing branch or publish an update', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final original = await _saveStartingBranches(store);
    final before = await _storedProfile(db);
    final beforeIds = (await _profileEvents(db)).map((row) => row.read<String>('id')).toSet();
    await store.security.applySessionUser(
      activeUser: _reader,
      currentRole: 'Settings reader',
      permissions: const {AppPermission.settingsView},
      rememberLogin: false,
    );

    expect(store.security.hasPermission(AppPermission.settingsView), isTrue);
    expect(store.security.hasPermission(AppPermission.settingsManage), isFalse);
    await expectLater(
      store.runtime.updateStoreProfile(_editExistingBranch(original)),
      throwsStateError,
    );
    expect(store.runtime.profile.branches.singleWhere((branch) => branch.id == _branch.id).name,
        'Cedar office');
    expect(await _storedProfile(db), before);
    expect((await _profileEvents(db)).map((row) => row.read<String>('id')).toSet(), beforeIds);
  });

  test('M02 warehouse creation normalizes physical identity and enables a stock receipt', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final warehouse = await store.inventory.createWarehouse(
      name: '  District depot  ',
      code: '  DD-17 ',
      location: ' 17 Pine Road ',
    );
    final row = (await BusinessSqliteStore.readWarehouses(db))
        .singleWhere((saved) => saved.id == warehouse.id);
    expect(row.name, 'District depot');
    expect(row.code, 'DD-17');
    expect(row.location, '17 Pine Road');
    expect(row.storeId, store.runtime.identity.storeId);
    final event = await db.customSelect(
      '''
      SELECT payload_json FROM sync_events
      WHERE entity_type = 'warehouse' AND entity_id = ? AND operation = 'create'
      ''',
      variables: [Variable<String>(warehouse.id)],
    ).getSingle();
    final payload = jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
    expect(payload['id'], warehouse.id);
    expect(payload['name'], 'District depot');
    expect(payload['code'], 'DD-17');

    const productId = 'm02-warehouse-receipt';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-DD-RECEIPT',
      stock: 0,
      cost: 3,
    ));
    expect(await support.sqliteWarehouseQuantity(
      productId: productId, warehouseId: warehouse.id, storeId: row.storeId,
    ), 0);
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 6,
      reason: 'First stock received at District depot',
    );
    expect(await support.sqliteWarehouseQuantity(
      productId: productId, warehouseId: warehouse.id, storeId: row.storeId,
    ), 6);
  });

  test('M02 warehouse creation rejects blank and duplicate names and a stock reader', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    await store.inventory.createWarehouse(name: 'Unique depot');
    final beforeIds = (await BusinessSqliteStore.readWarehouses(db)).map((row) => row.id).toSet();
    final beforeEvents = await db.customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'warehouse' ORDER BY id",
    ).get();

    await expectLater(store.inventory.createWarehouse(name: '  '), throwsArgumentError);
    await expectLater(store.inventory.createWarehouse(name: ' unique DEPOT '), throwsArgumentError);
    await store.security.applySessionUser(
      activeUser: _reader,
      currentRole: 'Stock reader',
      permissions: const {AppPermission.inventoryView},
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.inventoryView), isTrue);
    expect(store.security.hasPermission(AppPermission.inventoryWarehousesManage), isFalse);
    await expectLater(store.inventory.createWarehouse(name: 'Forbidden depot'), throwsStateError);

    expect((await BusinessSqliteStore.readWarehouses(db)).map((row) => row.id).toSet(), beforeIds);
    final afterEvents = await db.customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'warehouse' ORDER BY id",
    ).get();
    expect(afterEvents.map((row) => row.read<String>('id')),
        orderedEquals(beforeEvents.map((row) => row.read<String>('id'))));
  });
}
