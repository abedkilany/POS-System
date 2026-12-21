import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'stale remote product payload cannot replace a newer local product row',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r37-product',
          code: 'AUD-R37',
          stock: 0,
        ),
      );
      var current = store.catalog.products.singleWhere(
        (item) => item.id == 'audit-r37-product',
      );
      await store.catalog.addOrUpdateProduct(
        current.copyWith(name: 'Current product revision two'),
      );
      current = store.catalog.products.singleWhere(
        (item) => item.id == 'audit-r37-product',
      );
      await store.catalog.addOrUpdateProduct(
        current.copyWith(name: 'Current product revision three'),
      );
      current = store.catalog.products.singleWhere(
        (item) => item.id == 'audit-r37-product',
      );
      expect(current.version, 3);

      final stalePayload = current
          .copyWith(
            name: 'Stale remote product',
            version: 2,
            updatedAt: DateTime.utc(2025, 1, 1),
            deviceId: 'AUDIT-STALE-DEVICE',
            lastModifiedByDeviceId: 'AUDIT-STALE-DEVICE',
            syncStatus: 'synced',
          )
          .toJson();
      await store.sync.applyRemoteChanges(<SyncChange>[
        SyncChange(
          id: 'audit-r37-stale-product-change',
          entityType: 'product',
          entityId: current.id,
          operation: 'update',
          deviceId: 'AUDIT-STALE-DEVICE',
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          sequence: 2,
          createdAt: DateTime.utc(2025, 1, 1),
          payload: stalePayload,
        ),
      ]);

      final inMemory = store.catalog.products.singleWhere(
        (item) => item.id == current.id,
      );
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT name, version FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(current.id)],
      ).getSingle();
      expect(inMemory.name, 'Current product revision three');
      expect(inMemory.version, 3);
      expect(persisted.read<String>('name'), 'Current product revision three');
      expect(persisted.read<int>('version'), 3);
    },
  );
}
