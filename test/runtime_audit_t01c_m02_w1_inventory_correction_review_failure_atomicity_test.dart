import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-011-FA-01 failed correction review write splits cache from durable movement and event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final movement = StockMovement(
        id: 'audit-correction-review-failure',
        productId: 'audit-correction-product',
        productName: 'Audit correction product',
        type: 'auto_correction',
        quantity: -1,
        date: DateTime.utc(2026, 1, 2),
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
          id: 'audit-correction-reviewer',
          fullName: 'Audit Correction Reviewer',
          username: 'audit-correction-reviewer',
          passwordHash: '',
          roleId: 'audit-correction-reviewer-role',
          extraPermissions: <String>{AppPermission.inventoryCorrectionsManage},
        ),
        currentRole: 'Audit Correction Reviewer',
        permissions: const <String>{AppPermission.inventoryCorrectionsManage},
        rememberLogin: false,
      );
      const trigger = 'audit_m02_w1_reject_correction_review';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON stock_movements
        WHEN NEW.id = '${movement.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected correction review persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.inventory.reviewAutoCorrection(
            movement.id,
            note: 'verified after failure',
          ),
          throwsA(anything),
        );

        final cached = store.inventory.stockMovements
            .singleWhere((row) => row.id == movement.id);
        final durable = await database.customSelect(
          'SELECT reviewed_at, review_note, version FROM stock_movements WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(movement.id)],
        ).getSingle();
        final durableEvents = await database.customSelect(
          "SELECT id FROM sync_events WHERE entity_type = 'stock_movement' AND entity_id = ? AND operation = 'review'",
          variables: <Variable<Object>>[Variable<String>(movement.id)],
        ).get();
        final durablePendingChanges = await database.customSelect(
          '''SELECT event_id FROM pending_sync_changes
             WHERE entity_type = 'stock_movement' AND entity_id = ?
               AND operation = 'review' ''',
          variables: <Variable<Object>>[Variable<String>(movement.id)],
        ).get();
        expect(cached.isReviewed, isTrue);
        expect(cached.reviewNote, 'verified after failure');
        expect((durable.data['reviewed_at']?.toString() ?? '').trim(), isEmpty);
        expect(durable.read<String>('review_note'), isEmpty);
        expect(durable.read<int>('version'), 1);
        expect(durableEvents, isEmpty);
        expect(durablePendingChanges, isEmpty);
        expect(
          store.sync.changes.any((change) =>
              change.entityType == 'stock_movement' &&
              change.entityId == movement.id &&
              change.operation == 'review'),
          isTrue,
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
