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
    'AUD-T01C-M02-W2-INV-011-FA-01 failed review persistence splits cache and sync projection from durable movement',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final movement = StockMovement(
        id: 'w2-inv-011-review-failure',
        productId: 'w2-inv-011-product',
        productName: 'Review failure fixture',
        type: 'auto_correction',
        quantity: -1,
        date: DateTime.utc(2026, 3, 2, 9),
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        db,
        'stock_movements_v1',
        <Map<String, dynamic>>[movement.toJson()],
      );
      await store.runtime.refreshAfterDatabaseChange('stock_movements_v1');
      await store.sync.ensureLoaded();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w2-inv-011-reviewer',
          fullName: 'W2 Review Manager',
          username: 'w2-review-manager',
          passwordHash: '',
          roleId: 'w2-review-manager-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'W2 Review Manager',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );
      final syncEventCountBefore = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'stock_movement' AND entity_id = ? AND operation = 'review'",
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).getSingle()).read<int>('n');
      final pendingCountBefore = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes WHERE entity_type = 'stock_movement' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).getSingle()).read<int>('n');
      final cachedReviewEventsBefore = store.sync.changes
          .where((change) =>
              change.entityType == 'stock_movement' &&
              change.entityId == movement.id &&
              change.operation == 'review')
          .length;
      await db.customStatement('''
        CREATE TRIGGER w2_reject_auto_correction_review
        BEFORE UPDATE ON stock_movements
        WHEN NEW.id = '${movement.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected auto-correction review write failure');
        END
      ''');
      await db.customStatement('''
        CREATE TRIGGER w2_reject_auto_correction_review_insert
        BEFORE INSERT ON stock_movements
        WHEN NEW.id = '${movement.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected auto-correction review write failure');
        END
      ''');

      try {
        await expectLater(
          store.inventory.reviewAutoCorrection(
            movement.id,
            note: 'W2 retry witness',
          ),
          throwsA(anything),
        );

        final cached = store.inventory.stockMovements
            .singleWhere((item) => item.id == movement.id);
        expect(cached.isReviewed, isTrue);
        expect(cached.reviewNote, 'W2 retry witness');
        final durable = await db.customSelect(
          'SELECT reviewed_at, review_note, version FROM stock_movements WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(movement.id)],
        ).getSingle();
        expect(durable.read<String>('reviewed_at'), isEmpty);
        expect(durable.read<String>('review_note'), isEmpty);
        expect(durable.read<int>('version'), 1);
        expect(
          (await db.customSelect(
            "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'stock_movement' AND entity_id = ? AND operation = 'review'",
            variables: <Variable<Object>>[Variable<String>(movement.id)],
          ).getSingle()).read<int>('n'),
          syncEventCountBefore,
        );
        expect(
          (await db.customSelect(
            "SELECT COUNT(*) AS n FROM pending_sync_changes WHERE entity_type = 'stock_movement' AND entity_id = ?",
            variables: <Variable<Object>>[Variable<String>(movement.id)],
          ).getSingle()).read<int>('n'),
          pendingCountBefore,
        );
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'stock_movement' &&
                  change.entityId == movement.id &&
                  change.operation == 'review')
              .length,
          cachedReviewEventsBefore + 1,
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_auto_correction_review',
        );
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_auto_correction_review_insert',
        );
      }
    },
  );
}
