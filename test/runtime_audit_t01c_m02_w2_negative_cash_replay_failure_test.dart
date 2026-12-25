import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-015-RI-01 repeated negative-cash setting records two sync effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final desired = store.runtime.profile.copyWith(
        allowNegativeCashBalance: !store.runtime.profile.allowNegativeCashBalance,
      );
      final db = SqliteMigrationManager.database!;
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await store.runtime.updateStoreProfile(desired);
      await store.runtime.updateStoreProfile(desired);

      expect(store.runtime.profile.allowNegativeCashBalance,
          desired.allowNegativeCashBalance);
      final row = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persisted = jsonDecode(row.read<String>('value'))
          as Map<String, dynamic>;
      expect(persisted['allowNegativeCashBalance'],
          desired.allowNegativeCashBalance);
      final mirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(jsonDecode(mirrorRow.read<String>('value')), persisted);
      final eventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(eventsAfter.read<int>('n') - eventsBefore.read<int>('n'), 2);
      final recentEvents = await db.customSelect(
        "SELECT id, payload_json, is_synced FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
      ).get();
      expect(recentEvents, hasLength(2));
      for (final event in recentEvents) {
        final payload = jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>;
        expect(payload['allowNegativeCashBalance'],
            desired.allowNegativeCashBalance);
        final eventId = event.read<String>('id');
        final pendingRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final queueRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final expectedPending = event.read<int>('is_synced') == 0 ? 1 : 0;
        expect(pendingRows.read<int>('n'), expectedPending);
        expect(queueRows.read<int>('n'), expectedPending);
      }
      expect(recentEvents.map((event) => event.read<String>('id')).toSet(),
          hasLength(2));
    },
  );

  test(
    'AUD-T01C-M02-W2-SET-015-FA-01 failed policy save leaves cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final db = SqliteMigrationManager.database!;
      final beforeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeProfile =
          jsonDecode(beforeRow.read<String>('value')) as Map<String, dynamic>;
      final beforeMirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeMirror =
          jsonDecode(beforeMirrorRow.read<String>('value')) as Map<String, dynamic>;
      final desiredValue = !store.runtime.profile.allowNegativeCashBalance;
      final policyBefore = AccountingService.allowNegativeCashBalance;
      expect(policyBefore, store.runtime.profile.allowNegativeCashBalance);
      final eventCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      final changesBefore = store.sync.changes.length;
      String? attemptedEventId;
      await db.customStatement('''
        CREATE TRIGGER w2_reject_negative_cash_profile_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected negative-cash profile write failure');
        END
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(
            store.runtime.profile.copyWith(
              allowNegativeCashBalance: desiredValue,
            ),
          ),
          throwsA(anything),
        );

        expect(store.runtime.profile.allowNegativeCashBalance, desiredValue);
        expect(AccountingService.allowNegativeCashBalance, desiredValue);
        final afterRow = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'store_profile_v5'",
        ).getSingle();
        final afterProfile =
            jsonDecode(afterRow.read<String>('value')) as Map<String, dynamic>;
        expect(afterProfile, beforeProfile);
        final afterMirrorRow = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
        ).getSingle();
        expect(jsonDecode(afterMirrorRow.read<String>('value')), beforeMirror);
        final eventCountAfter = await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
          "AND operation = 'update'",
        ).getSingle();
        expect(eventCountAfter.read<int>('n') - eventCountBefore.read<int>('n'), 1);
        final stagedChanges = store.sync.changes.skip(changesBefore).where(
              (change) =>
                  change.entityType == 'store_profile' &&
                  change.entityId == 'store' &&
                  change.operation == 'update',
            );
        expect(stagedChanges, hasLength(1));
        final eventId = stagedChanges.single.id;
        attemptedEventId = eventId;
        final durableEvent = await db.customSelect(
          'SELECT id, payload_json, is_synced FROM sync_events WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final eventPayload =
            jsonDecode(durableEvent.read<String>('payload_json'))
                as Map<String, dynamic>;
        expect(eventPayload['allowNegativeCashBalance'], desiredValue);
        final pendingRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final queueRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final expectedPending = durableEvent.read<int>('is_synced') == 0 ? 1 : 0;
        expect(pendingRows.read<int>('n'), expectedPending);
        expect(queueRows.read<int>('n'), expectedPending);
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_negative_cash_profile_write',
        );
      }
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(
        store.runtime.profile.allowNegativeCashBalance,
        beforeProfile['allowNegativeCashBalance'],
      );
      expect(
        AccountingService.allowNegativeCashBalance,
        beforeProfile['allowNegativeCashBalance'],
      );
      expect(
        store.sync.changes.any((change) => change.id == attemptedEventId),
        isTrue,
      );
    },
  );
}
