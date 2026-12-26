import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SET-002-I-01 invalid persisted financial profile reloads with safe values',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final malformedProfile = <String, Object?>{
        'name': '  ',
        'baseCurrency': 'NO-SUCH-CURRENCY',
        'currency': 'NO-SUCH-CURRENCY',
        'usdToLbpRate': -1,
        'priceDisplayMode': 'unrecognized-mode',
        'defaultProductCurrency': 'EUR',
        'defaultSaleInvoiceCurrency': 'EUR',
        'defaultSalePaymentCurrency': 'EUR',
        'priceStorageDecimals': 99,
        'documentNumbering': <String, Object?>{},
        'branches': <Map<String, Object?>>[
          <String, Object?>{'id': 'blank-branch', 'name': '   '},
          <String, Object?>{'id': 'valid-branch', 'name': 'North'},
        ],
      };
      await database.customStatement(
        "UPDATE settings SET value = ? WHERE key = 'store_profile_v5'",
        <Variable<Object>>[Variable<String>(jsonEncode(malformedProfile))],
      );

      await store.runtime.reloadAllAfterDatabaseChange();

      expect(store.runtime.profile.name, 'Ventio');
      expect(store.runtime.profile.baseCurrency, 'USD');
      expect(store.runtime.profile.currency, 'USD');
      expect(store.runtime.profile.usdToLbpRate, 89500);
      expect(store.runtime.profile.defaultProductCurrency, 'USD');
      expect(store.runtime.profile.defaultSaleInvoiceCurrency, 'USD');
      expect(store.runtime.profile.defaultSalePaymentCurrency, 'USD');
      expect(store.runtime.profile.priceDisplayMode, 'default');
      expect(store.runtime.profile.priceStorageDecimals, 6);
      expect(store.runtime.profile.documentNumbering.invoicePrefix, 'INV-');
      expect(store.runtime.profile.branches, hasLength(1));
      expect(store.runtime.profile.branches.single.id, 'valid-branch');
      final persistedRaw = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(
        jsonDecode(persistedRaw.read<String>('value')),
        malformedProfile,
      );
    },
  );
}
