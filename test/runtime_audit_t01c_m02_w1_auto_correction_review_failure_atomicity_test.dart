import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-011-FA-01 review write failure compares live and durable correction',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final movement = StockMovement(
        id: 'm02-w1-review-write-failure',
        productId: 'm02-w1-review-product',
        productName: 'M02 W1 review failure fixture',
        type: 'auto_correction',
        quantity: -1,
        date: DateTime.utc(2026, 6, 15),
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        'stock_movements_v1',
        <Map<String, dynamic>>[movement.toJson()],
      );
      await store.runtime.refreshAfterDatabaseChange('stock_movements_v1');
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-review-failure-manager',
          fullName: 'M02 W1 review manager',
          username: 'm02-w1-review-failure-manager',
          passwordHash: '',
          roleId: 'm02-w1-review-failure-manager',
        ),
        currentRole: 'm02-w1-review-failure-manager',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );
      await database.customStatement('''
        CREATE TRIGGER w1_reject_auto_correction_review
        BEFORE UPDATE OF reviewed_at ON stock_movements
        WHEN OLD.id = 'm02-w1-review-write-failure'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 review write failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_auto_correction_review',
        );
      });

      await expectLater(
        store.inventory.reviewAutoCorrection(
          movement.id,
          note: 'M02 W1 failure candidate',
        ),
        throwsA(isNotNull),
      );

      final liveMovement = store.inventory.stockMovements
          .singleWhere((item) => item.id == movement.id);
      expect(liveMovement.isReviewed, isTrue);
      expect(liveMovement.reviewNote, 'M02 W1 failure candidate');
      expect(
        store.sync.changes.any((change) =>
            change.entityType == 'stock_movement' &&
            change.entityId == movement.id &&
            change.operation == 'review'),
        isTrue,
      );
      final durableMovement = await BusinessSqliteStore.readStockMovements(
        database,
      );
      final durable = durableMovement.singleWhere((item) => item.id == movement.id);
      expect(durable.isReviewed, isFalse);
      expect(durable.version, movement.version);
      final durableEvents = await database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'stock_movement' AND entity_id = ? AND operation = 'review'",
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).get();
      expect(durableEvents, isEmpty);
      final durablePendingChanges = await database.customSelect(
        '''SELECT event_id FROM pending_sync_changes
           WHERE entity_type = 'stock_movement' AND entity_id = ?''',
        variables: <Variable<Object>>[Variable<String>(movement.id)],
      ).get();
      expect(durablePendingChanges, isEmpty);
    },
  );
}
