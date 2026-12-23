import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _applySettingsActor(
  AppStore store, {
  required String id,
  required Set<String> permissions,
}) => store.security.applySessionUser(
  activeUser: AppUser(
    id: id,
    fullName: id,
    username: id,
    passwordHash: '',
    roleId: id,
    extraPermissions: permissions,
  ),
  currentRole: id,
  permissions: permissions,
  rememberLogin: false,
);

Future<Map<String, dynamic>> _storedProfile() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).getSingle();
  return jsonDecode(row.read<String>('value')) as Map<String, dynamic>;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 settings grant saves currency profile and SQLite matches cache', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;

    await _applySettingsActor(
      store,
      id: 'm02-w1-settings-viewer',
      permissions: const {AppPermission.settingsView},
    );
    expect(store.security.hasPermission(AppPermission.settingsView), isTrue);
    expect(store.security.hasPermission(AppPermission.settingsManage), isFalse);
    final before = store.runtime.profile;
    const readSettings = "SELECT value FROM settings WHERE key = 'store_profile_v5'";
    final storedBefore = (await db.customSelect(readSettings).get())
        .map((row) => row.data).toList();
    await expectLater(
      store.runtime.updateStoreProfile(before.copyWith(
        baseCurrency: 'LBP',
        usdToLbpRate: 89500,
      )),
      throwsStateError,
    );
    expect(store.runtime.profile.baseCurrency, before.baseCurrency);
    expect((await db.customSelect(readSettings).get()).map((row) => row.data),
        storedBefore);

    await _applySettingsActor(
      store,
      id: 'm02-w1-settings-manager',
      permissions: const {AppPermission.settingsManage},
    );
    expect(store.security.hasPermission(AppPermission.settingsManage), isTrue);
    final updated = before.copyWith(
      currency: 'LBP',
      baseCurrency: 'LBP',
      usdToLbpRate: 89500,
      currencies: const [
        FinancialCurrency(
          code: 'USD', name: 'US Dollar', symbol: r'$',
          decimalPlaces: 2, cashDecimalPlaces: 2),
        FinancialCurrency(
          code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
          decimalPlaces: 0, cashDecimalPlaces: 0, isBase: true),
      ],
      exchangeRates: [
        CurrencyExchangeRate(
          id: 'm02-w1-usd-lbp-rate',
          fromCurrency: 'USD',
          toCurrency: 'LBP',
          rate: 89500,
          effectiveAt: DateTime.utc(2026, 6, 1),
          source: 'manual',
        ),
        CurrencyExchangeRate(
          id: 'm02-w1-usd-lbp-later-rate',
          fromCurrency: 'USD',
          toCurrency: 'LBP',
          rate: 92000,
          effectiveAt: DateTime.utc(2026, 6, 20),
          source: 'manual',
        ),
      ],
    );
    await store.runtime.updateStoreProfile(updated);

    // This is the live AppStore cache; the query below independently reads SQLite.
    expect(store.runtime.profile.baseCurrency, 'LBP');
    expect(store.runtime.profile.usdToLbpRate, 89500);
    expect(
      store.runtime.profile.exchangeRateForDate(
        'USD', 'LBP', effectiveAt: DateTime.utc(2026, 6, 10),
      )?.rate,
      89500,
    );
    final june10 = DateTime.utc(2026, 6, 10);
    final june25 = DateTime.utc(2026, 6, 25);
    expect(convertCurrency(
      2.35, 'USD', 'LBP', store.runtime.profile, effectiveAt: june10,
    ), 210325);
    expect(convertCurrency(
      2.35, 'USD', 'LBP', store.runtime.profile, effectiveAt: june25,
    ), 216200);
    expect(convertCurrency(
      179000, 'LBP', 'USD', store.runtime.profile, effectiveAt: june10,
    ), 2);
    final durable = await _storedProfile();
    expect(durable['baseCurrency'], 'LBP');
    expect(durable['usdToLbpRate'], 89500);
    final durableRates = durable['exchangeRates'] as List<dynamic>;
    expect(durableRates.cast<Map<String, dynamic>>().map((rate) => (
      rate['id'], rate['rate'],
    )), unorderedEquals([
      ('m02-w1-usd-lbp-rate', 89500),
      ('m02-w1-usd-lbp-later-rate', 92000),
    ]));
  });
}
