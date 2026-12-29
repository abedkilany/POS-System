import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/stock_movement.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-INV011-FA-01 failed correction review preserves movement and sync preimages and can retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final movement = StockMovement(
        id: 'r17-inv011-review-movement',
        productId: 'r17-inv011-review-product',
        productName: 'R17 review fixture',
        type: 'auto_correction',
        quantity: -1,
        date: DateTime.utc(2026, 6, 12, 9),
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await BusinessSqliteStore.upsertEntityPayload(
        db,
        'stock_movements_v1',
        movement.toJson(),
      );
      await store.runtime.refreshAfterDatabaseChange('stock_movements_v1');
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-inv011-review-manager',
          fullName: 'R17 Review Manager',
          username: 'r17-inv011-review-manager',
          passwordHash: '',
          roleId: 'r17-inv011-review-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'r17-inv011-review-manager-role',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );

      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'stock_movements',
          'pending_sync_changes',
          'sync_events',
          'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((row) => row.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final durableBefore = await snapshot();
      final cachedBefore = store.inventory.stockMovements
          .singleWhere((item) => item.id == movement.id);
      expect(cachedBefore.isReviewed, isFalse);
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_auto_correction_review
        BEFORE INSERT ON stock_movements
        WHEN NEW.id = '${movement.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 auto correction review failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.reviewAutoCorrection(movement.id, note: 'verified count'),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 auto correction review failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_auto_correction_review',
        );
      }

      expect(await snapshot(), durableBefore);
      final cachedAfterFailure = store.inventory.stockMovements
          .singleWhere((item) => item.id == movement.id);
      expect(cachedAfterFailure.isReviewed, isFalse);
      expect(cachedAfterFailure.version, cachedBefore.version);

      await store.inventory.reviewAutoCorrection(movement.id, note: 'verified count');
      final persisted = await db.customSelect(
        'SELECT reviewed_at, reviewed_by, review_note, version, sync_status '
        'FROM stock_movements WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).getSingle();
      expect(persisted.read<String>('reviewed_at'), isNotEmpty);
      expect(persisted.read<String>('reviewed_by'), 'R17 Review Manager');
      expect(persisted.read<String>('review_note'), 'verified count');
      expect(persisted.read<int>('version'), cachedBefore.version + 1);
      expect(persisted.read<String>('sync_status'), 'pending');
      expect(
        store.inventory.stockMovements
            .singleWhere((item) => item.id == movement.id)
            .reviewNote,
        'verified count',
      );
      final syncCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'stock_movement' AND entity_id = ? "
        "AND operation = 'review'",
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).getSingle();
      expect((syncCount.data['n'] as num).toInt(), 1);
    },
  );
}
