import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-001-FA-01 failed product insert exposes split state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'w3-prd001-failure-product';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-prd001-manager',
          fullName: 'W3 PRD001 Manager',
          username: 'w3-prd001-manager',
          passwordHash: '',
          roleId: 'w3-prd001-manager-role',
          extraPermissions: <String>{AppPermission.productsCreate},
        ),
        currentRole: 'w3-prd001-manager-role',
        permissions: const <String>{AppPermission.productsCreate},
        rememberLogin: false,
      );
      final db = SqliteMigrationManager.database!;
      Future<int> durableCount(String table) async {
        final row = await db.customSelect(
          'SELECT COUNT(*) AS n FROM $table '
          "WHERE entity_type = 'product' AND entity_id = ? "
          "AND operation = 'create'",
          variables: const <Variable<Object>>[Variable<String>(productId)],
        ).getSingle();
        return row.read<int>('n');
      }

      final pendingBefore = await durableCount('pending_sync_changes');
      final eventsBefore = await durableCount('sync_events');
      final changesBefore = store.sync.changes.where(
        (change) =>
            change.entityType == 'product' &&
            change.entityId == productId &&
            change.operation == 'create',
      ).length;
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_product_create
        BEFORE INSERT ON products
        WHEN NEW.id = 'w3-prd001-failure-product'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 product create persistence failure');
        END
      ''');
      try {
        await expectLater(
          store.catalog.addOrUpdateProduct(support.phase5Product(
            id: productId,
            code: 'W3-PRD001-FA',
            stock: 0,
          )),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected W3 product create persistence failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_abort_product_create',
        );
      }

      expect(store.catalog.productById(productId), isNotNull);
      final durableProductCount = await db.customSelect(
        'SELECT COUNT(*) AS n FROM products WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(durableProductCount.read<int>('n'), 0);
      expect(await durableCount('pending_sync_changes'), pendingBefore + 1);
      expect(await durableCount('sync_events'), eventsBefore + 1);
      expect(
        store.sync.changes.where(
          (change) =>
              change.entityType == 'product' &&
              change.entityId == productId &&
              change.operation == 'create',
        ),
        hasLength(changesBefore + 1),
      );
    },
  );
}
