import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _productId = 'r17-a05-w3-aux004-failure-product';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A05-W3-01 AUX-004 cleanup failure restores preimage and permits retry',
    () async {
      final fixture = await M03Fixture.open();
      final store = fixture.store;
      await store.catalog.addOrUpdateProduct(
        Product(
          id: _productId,
          code: 'R17-A05-W3-FAILURE',
          name: 'R17 cleanup failure fixture',
          price: 4,
          cost: 2,
          stock: 0,
          category: 'Audit',
        ),
      );
      await store.catalog.deleteProduct(_productId);
      await store.sync.markAllChangesSynced();

      final db = SqliteMigrationManager.database!;
      final durablePreimageRows = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(durablePreimageRows, hasLength(1));
      final durablePreimage = durablePreimageRows.single.data;
      final tombstonePreimage = durablePreimage['deleted_at'];
      expect(tombstonePreimage, isA<String>());
      expect(tombstonePreimage as String, isNotEmpty);
      final eventPreimage = (await db.customSelect(
        "SELECT * FROM sync_events WHERE entity_type = 'product' "
        'AND entity_id = ? ORDER BY sequence, created_at, id',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get()).map((row) => row.data).toList();
      final queuePreimage = (await db.customSelect(
        "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
        "WHERE e.entity_type = 'product' AND e.entity_id = ? ORDER BY q.id",
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get()).map((row) => row.data).toList();
      final legacyMirrorPreimage = (await db.customSelect(
        "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
      ).get()).map((row) => row.data).toList();

      Future<List<Map<String, Object?>>> backupRows() async =>
          (await db.customSelect(
            "SELECT * FROM settings WHERE key = 'tombstone_cleanup_verified_backup_v1'",
          ).get()).map((row) => row.data).toList();
      final receiptBefore = await backupRows();
      var notifications = 0;
      store.addListener(() => notifications++);

      await db.customStatement('''
        CREATE TRIGGER r17_a05_w3_abort_cleanup_delete
        AFTER DELETE ON products
        WHEN OLD.id = '$_productId'
        BEGIN
          SELECT RAISE(ABORT, 'R17-A05-W3 injected typed-delete failure');
        END
      ''');

      Object? cleanupError;
      try {
        await store.sync.cleanupSoftDeletedRecords(retention: Duration.zero);
      } catch (error) {
        cleanupError = error;
      }
      expect(cleanupError, isNotNull);
      expect(
        cleanupError.toString(),
        contains('R17-A05-W3 injected typed-delete failure'),
      );

      expect(
        store.catalog.allProductsForDiagnostics.any(
          (product) => product.id == _productId && product.isDeleted,
        ),
        isTrue,
      );
      expect(await backupRows(), receiptBefore);
      expect(notifications, 0);
      final persisted = await db.customSelect(
        'SELECT id, deleted_at FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(_productId)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.data, equals(durablePreimage));
      expect(
        persisted.single.read<String>('deleted_at'),
        equals(tombstonePreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT * FROM sync_events WHERE entity_type = 'product' "
          'AND entity_id = ? ORDER BY sequence, created_at, id',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get()).map((row) => row.data).toList(),
        equals(eventPreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT q.* FROM sync_queue q JOIN sync_events e ON e.id = q.change_id "
          "WHERE e.entity_type = 'product' AND e.entity_id = ? ORDER BY q.id",
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get()).map((row) => row.data).toList(),
        equals(queuePreimage),
      );
      expect(
        (await db.customSelect(
          "SELECT key, value FROM local_key_values WHERE key = 'products_v4'",
        ).get()).map((row) => row.data).toList(),
        equals(legacyMirrorPreimage),
      );

      await db.customStatement(
        'DROP TRIGGER r17_a05_w3_abort_cleanup_delete',
      );
      expect(
        await store.sync.cleanupSoftDeletedRecords(retention: Duration.zero),
        1,
      );
      expect(
        store.catalog.allProductsForDiagnostics.any(
          (product) => product.id == _productId && product.isDeleted,
        ),
        isFalse,
      );
      expect(await backupRows(), hasLength(1));
      expect(
        await db.customSelect(
          'SELECT id FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(_productId)],
        ).get(),
        isEmpty,
      );
    },
  );
}
