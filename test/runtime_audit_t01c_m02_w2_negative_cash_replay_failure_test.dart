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
      final eventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(eventsAfter.read<int>('n') - eventsBefore.read<int>('n'), 2);
      final recentEvents = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
      ).get();
      expect(recentEvents, hasLength(2));
      for (final event in recentEvents) {
        final payload = jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>;
        expect(payload['allowNegativeCashBalance'],
            desired.allowNegativeCashBalance);
      }
    },
  );

  test(
    'AUD-T01C-M02-W2-SET-015-FA-01 failed policy save leaves cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final beforeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeProfile =
          jsonDecode(beforeRow.read<String>('value')) as Map<String, dynamic>;
      final desiredValue = !store.runtime.profile.allowNegativeCashBalance;
      final policyBefore = AccountingService.allowNegativeCashBalance;
      expect(policyBefore, store.runtime.profile.allowNegativeCashBalance);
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
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_negative_cash_profile_write',
        );
      }
    },
  );
}
