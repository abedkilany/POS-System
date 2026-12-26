import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. This test observes the print-profile failure
// postimage in the live profile, durable rows, and sync outbox.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-012-FA-01 failed print-profile write exposes cache and outbox split',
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
      final nextSetting = !store.runtime.profile.printSettings
          .printSalesInvoiceAfterSave;
      final eventCountBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      final changesBefore = store.sync.changes.length;

      await db.customStatement('''
        CREATE TRIGGER w2_reject_print_profile_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected print-profile persistence failure');
        END
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(
            store.runtime.profile.copyWith(
              printSettings: store.runtime.profile.printSettings.copyWith(
                printSalesInvoiceAfterSave: nextSetting,
              ),
            ),
          ),
          throwsA(anything),
        );

        // Observe the live consumer as well as durable settings and sync state.
        expect(
          store.runtime.profile.printSettings.printSalesInvoiceAfterSave,
          nextSetting,
        );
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
        final staged = store.sync.changes.skip(changesBefore).where(
              (change) => change.entityType == 'store_profile',
            );
        expect(staged, hasLength(1));
        final attempted = staged.single.payload;
        expect(
          ((attempted['printSettings'] as Map<String, dynamic>)
              ['printSalesInvoiceAfterSave']),
          nextSetting,
        );

        final event = await db.customSelect(
          "SELECT id, payload_json, is_synced FROM sync_events "
          "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
          "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
        ).getSingle();
        final eventPayload =
            jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
        expect(
          ((eventPayload['printSettings'] as Map<String, dynamic>)
              ['printSalesInvoiceAfterSave']),
          nextSetting,
        );
        final eventId = event.read<String>('id');
        final pending = await db.customSelect(
          'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final queue = await db.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle();
        final expectedPending = event.read<int>('is_synced') == 0 ? 1 : 0;
        expect(pending.read<int>('n'), expectedPending);
        expect(queue.read<int>('n'), expectedPending);
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS w2_reject_print_profile_write');
      }
    },
  );
}
