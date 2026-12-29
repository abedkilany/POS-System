import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<String?> _durableProfileJson() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).get();
  return rows.isEmpty ? null : rows.single.read<String>('value');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A03-W3-SET-007-C-01 overlapping exchange-rate saves persist one full winning snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      final initial = store.runtime.profile;
      final effectiveAt = DateTime.utc(2026, 2, 3);
      const rateId = 'r17-a03-w3-set007-usd-lbp';
      final rateA = CurrencyExchangeRate(
        id: rateId,
        fromCurrency: 'USD',
        toCurrency: 'LBP',
        rate: 91234.5,
        effectiveAt: effectiveAt,
        source: 'manual',
        note: 'R17 winner candidate A',
      );
      final rateB = CurrencyExchangeRate(
        id: rateId,
        fromCurrency: 'USD',
        toCurrency: 'LBP',
        rate: 98765.4,
        effectiveAt: effectiveAt,
        source: 'manual',
        note: 'R17 competing snapshot B',
      );
      StoreProfile profileWithRate(CurrencyExchangeRate rate) {
        final nextRates = <CurrencyExchangeRate>[
          ...initial.exchangeRates.where((item) => item.id != rate.id),
          rate,
        ];
        final legacyUsdLbp = rate.fromCurrency == 'USD' &&
                rate.toCurrency == 'LBP'
            ? rate.rate
            : initial.usdToLbpRate;
        return initial.copyWith(
          exchangeRates: nextRates,
          usdToLbpRate: legacyUsdLbp,
        );
      }

      final profileA = profileWithRate(rateA);
      final profileB = profileWithRate(rateB);
      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(
          profileA,
          requestId: 'r17-a03-w3-set007-rate-a',
        ),
        store.runtime.updateStoreProfile(
          profileB,
          requestId: 'r17-a03-w3-set007-rate-b',
        ),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile.toJson();
      final durable = await _durableProfileJson();
      expect(durable, isNotNull);
      final durableProfile = StoreProfile.fromJson(
        jsonDecode(durable!) as Map<String, dynamic>,
      );
      expect(saved, anyOf(equals(profileA.toJson()), equals(profileB.toJson())));
      expect(durableProfile.toJson(), saved);
      expect(
        store.runtime.profile.exchangeRateForDate(
          'USD',
          'LBP',
          effectiveAt: effectiveAt,
        )?.note,
        saved['exchangeRates'] is List &&
                (saved['exchangeRates'] as List).any(
                  (item) => (item as Map)['note'] == rateA.note,
                )
            ? rateA.note
            : rateB.note,
      );
    },
  );
}
