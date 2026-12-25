import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _reopenProductStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final reopened =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  final db = SqliteMigrationManager.database;
  if (!reopened.sqliteFoundationReady || db == null) {
    throw StateError('The isolated product database did not reopen.');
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

  test(
    'AUD-T01C-M02-W3-PRD-001-N-01 product creation persists normalized catalog data',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-create';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W3-PRODUCT-CREATE',
        name: 'M02 W3 Created Product',
        stock: 0,
        price: 12.5,
        cost: 7.25,
      );

      await store.catalog.addOrUpdateProduct(product);

      final created = store.catalog.productById(productId);
      expect(created, isNotNull);
      expect(created!.code, 'M02-W3-PRODUCT-CREATE');
      expect(created.name, 'M02 W3 Created Product');
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, code, name, price, cost, deleted_at FROM products '
        'WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(row.read<String>('id'), productId);
      expect(row.read<String>('code'), created.code);
      expect(row.read<String>('name'), created.name);
      expect(row.read<double>('price'), 12.5);
      expect(row.read<double>('cost'), 7.25);
      expect(row.read<String>('deleted_at'), isEmpty);
      final syncRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT entity_id, operation, payload_json FROM pending_sync_changes "
        "WHERE entity_type = 'product' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(syncRow.read<String>('entity_id'), productId);
      expect(syncRow.read<String>('operation'), 'create');
      final syncPayload =
          jsonDecode(syncRow.read<String>('payload_json')) as Map;
      expect(syncPayload['id'], productId);
      expect(syncPayload['code'], 'M02-W3-PRODUCT-CREATE');
      expect(syncPayload['name'], 'M02 W3 Created Product');
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-001-P-01 create without product permission has no effect',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-product-create-reader',
          fullName: 'M02 Product Reader',
          username: 'm02-w3-product-create-reader',
          passwordHash: '',
          roleId: 'm02-w3-product-create-reader',
        ),
        currentRole: 'M02 Product Reader',
        permissions: const <String>{AppPermission.productsView},
        rememberLogin: false,
      );
      const productId = 'm02-w3-product-create-denied';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W3-PRODUCT-DENIED',
        name: 'M02 W3 Denied Product',
        stock: 0,
      );

      expect(store.security.hasPermission(AppPermission.productsCreate), isFalse);
      await expectLater(
        store.catalog.addOrUpdateProduct(product),
        throwsA(isA<StateError>()),
      );

      expect(store.catalog.productById(productId), isNull);
      final count = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(count.read<int>('n'), 0);
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-001-R-01 created product survives closing and reopening SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-create-restart';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRODUCT-RESTART',
        name: 'M02 W3 Restart Product',
        stock: 0,
        price: 14.25,
        cost: 8.5,
      ));

      final reopened = await _reopenProductStore();
      final product = reopened.catalog.productById(productId);
      expect(product, isNotNull);
      expect(product!.code, 'M02-W3-PRODUCT-RESTART');
      expect(product.name, 'M02 W3 Restart Product');
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, code, name, price, cost, deleted_at FROM products '
        'WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(persisted.read<String>('id'), productId);
      expect(persisted.read<String>('code'), 'M02-W3-PRODUCT-RESTART');
      expect(persisted.read<String>('name'), 'M02 W3 Restart Product');
      expect(persisted.read<double>('price'), 14.25);
      expect(persisted.read<double>('cost'), 8.5);
      expect(persisted.read<String>('deleted_at'), isEmpty);
    },
  );
}
