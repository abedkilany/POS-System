import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SET-006-FA-01 rejected currency profile write preserves SQLite and sync state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final beforeProfile = store.runtime.profile;
      final beforeStoredProfile = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingleOrNull();
      final beforeSyncCount = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
      ).getSingle();

      const trigger = 'audit_m02_w1_reject_currency_profile_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected currency profile persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(beforeProfile.copyWith(
            baseCurrency: 'LBP',
            currencies: beforeProfile.currencies
                .map((item) => item.copyWith(isBase: item.code == 'LBP'))
                .toList(growable: false),
            exchangeRates: <CurrencyExchangeRate>[
              CurrencyExchangeRate(
                id: 'audit-currency-failure-rate',
                fromCurrency: 'USD',
                toCurrency: 'LBP',
                rate: 91000,
                effectiveAt: DateTime.utc(2026, 2, 1),
              ),
            ],
            defaultSaleInvoiceCurrency: 'LBP',
          )),
          throwsA(anything),
        );

        final afterProfile = store.runtime.profile;
        final afterStoredProfile = await database.customSelect(
          "SELECT value FROM settings WHERE key = 'store_profile_v5'",
        ).getSingleOrNull();
        final afterSyncCount = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
        ).getSingle();
        expect(afterProfile.baseCurrency, beforeProfile.baseCurrency);
        expect(afterProfile.currencies, beforeProfile.currencies);
        expect(afterProfile.exchangeRates, beforeProfile.exchangeRates);
        expect(
          afterProfile.defaultSaleInvoiceCurrency,
          beforeProfile.defaultSaleInvoiceCurrency,
        );
        expect(afterStoredProfile?.data['value'], beforeStoredProfile?.data['value']);
        expect(
          (afterSyncCount.data['n'] as num).toInt(),
          (beforeSyncCount.data['n'] as num).toInt(),
        );
        expect(
          store.sync.changes.where((item) => item.entityType == 'store_profile'),
          isEmpty,
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
