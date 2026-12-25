import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-007-C-01 concurrent exchange-rate writes persist one complete writer',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final initial = store.runtime.profile;
      final profileA = initial.copyWith(
        usdToLbpRate: 93000,
        exchangeRates: <CurrencyExchangeRate>[
          CurrencyExchangeRate(
            id: 'm02-w2-set-007-rate-a',
            fromCurrency: 'USD',
            toCurrency: 'LBP',
            rate: 93000,
            effectiveAt: DateTime.utc(2026, 1, 1),
          ),
        ],
      );
      final profileB = initial.copyWith(
        usdToLbpRate: 94000,
        exchangeRates: <CurrencyExchangeRate>[
          CurrencyExchangeRate(
            id: 'm02-w2-set-007-rate-b',
            fromCurrency: 'USD',
            toCurrency: 'LBP',
            rate: 94000,
            effectiveAt: DateTime.utc(2026, 1, 2),
          ),
        ],
      );

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(profileA),
        store.runtime.updateStoreProfile(profileB),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final db = SqliteMigrationManager.database!;
      final row = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persisted =
          jsonDecode(row.read<String>('value')) as Map<String, dynamic>;
      final rates = persisted['exchangeRates'] as List<dynamic>;
      expect(rates, hasLength(1));
      final rate = rates.single as Map<String, dynamic>;
      final isWriterA = rate['id'] == 'm02-w2-set-007-rate-a' &&
          rate['rate'] == 93000 &&
          persisted['usdToLbpRate'] == 93000;
      final isWriterB = rate['id'] == 'm02-w2-set-007-rate-b' &&
          rate['rate'] == 94000 &&
          persisted['usdToLbpRate'] == 94000;
      expect(isWriterA || isWriterB, isTrue);
      expect(store.runtime.profile.exchangeRates.single.id, rate['id']);

      final events = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
      ).get();
      expect(events, hasLength(2));
      final observedRates = <int>{};
      for (final event in events) {
        final payload = jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>;
        final payloadRates = payload['exchangeRates'] as List<dynamic>;
        expect(payloadRates, hasLength(1));
        final payloadRate = payloadRates.single as Map<String, dynamic>;
        final payloadRateValue = (payloadRate['rate'] as num).toInt();
        expect(payload['usdToLbpRate'], payloadRateValue);
        expect(payloadRateValue, anyOf(93000, 94000));
        observedRates.add(payloadRateValue);
      }
      expect(observedRates, {93000, 94000});
    },
  );
}
