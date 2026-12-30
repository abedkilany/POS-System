import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_balance_policy_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/settings/organization_logo_input_validation.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<StoreProfile> _durableProfile() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).get();
  expect(rows, hasLength(1));
  return StoreProfile.fromJson(
    jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>,
  );
}

Future<void> _raceProfiles(
  dynamic store,
  StoreProfile first,
  StoreProfile second,
  String prefix,
) async {
  await Future.wait<void>([
    store.runtime.updateStoreProfile(first, requestId: '$prefix-a'),
    store.runtime.updateStoreProfile(second, requestId: '$prefix-b'),
  ]);
  await store.runtime.reloadAllAfterDatabaseChange();
  final saved = store.runtime.profile.toJson();
  expect(saved, anyOf(equals(first.toJson()), equals(second.toJson())));
  expect((await _durableProfile()).toJson(), saved);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SET-004 legal details persist one complete winning snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(
      legalName: 'Company legal A', vatNumber: 'VAT-A',
      taxRegistrationNumber: 'TAX-A', commercialRegisterNumber: 'REG-A',
      country: 'Country A', governorate: 'Governorate A', city: 'City A',
      address: 'Address A',
    );
    final second = initial.copyWith(
      legalName: 'Company legal B', vatNumber: 'VAT-B',
      taxRegistrationNumber: 'TAX-B', commercialRegisterNumber: 'REG-B',
      country: 'Country B', governorate: 'Governorate B', city: 'City B',
      address: 'Address B',
    );
    await _raceProfiles(store, first, second, 'r18-a01-set004');
  });

  test('SET-005 rejects corrupt and oversized logo bytes before accepting input', () async {
    const maxBytes = 2 * 1024 * 1024;
    expect(
      await validateOrganizationLogoImage(Uint8List.fromList([1, 2, 3]), maxBytes: maxBytes),
      OrganizationLogoInputValidation.invalidImage,
    );
    expect(
      await validateOrganizationLogoImage(Uint8List(maxBytes + 1), maxBytes: maxBytes),
      OrganizationLogoInputValidation.tooLarge,
    );
    // A valid one-pixel PNG exercises the platform image decoder.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
    );
    expect(
      await validateOrganizationLogoImage(Uint8List.fromList(png), maxBytes: maxBytes),
      OrganizationLogoInputValidation.accepted,
    );
  });

  test('SET-007 exchange rate durable readback matches the conversion consumer', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final at = DateTime.utc(2026, 3, 1);
    final rateA = CurrencyExchangeRate(
      id: 'r18-set007', fromCurrency: 'USD', toCurrency: 'LBP', rate: 90000,
      effectiveAt: at, source: 'manual', note: 'A',
    );
    final rateB = rateA.copyWith(rate: 91000, note: 'B');
    StoreProfile withRate(CurrencyExchangeRate rate) => initial.copyWith(
      exchangeRates: [...initial.exchangeRates.where((e) => e.id != rate.id), rate],
      usdToLbpRate: rate.rate,
    );
    final first = withRate(rateA);
    final second = withRate(rateB);
    await _raceProfiles(store, first, second, 'r18-a01-set007');
    final savedRate = store.runtime.profile.exchangeRateForDate(
      'USD', 'LBP', effectiveAt: at,
    );
    expect(savedRate?.rate, store.runtime.profile.usdToLbpRate);
    expect(savedRate?.note, anyOf('A', 'B'));
  });

  test('SET-008 competing numbering edits persist one coherent configuration', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(documentNumbering: const DocumentNumberingSettings(
      invoicePrefix: 'R18-A-', quotePrefix: 'R18-A-Q-',
      purchasePrefix: 'R18-A-P-', deliveryNotePrefix: 'R18-A-D-', returnPrefix: 'R18-A-R-',
    ));
    final second = initial.copyWith(documentNumbering: const DocumentNumberingSettings(
      invoicePrefix: 'R18-B-', quotePrefix: 'R18-B-Q-',
      purchasePrefix: 'R18-B-P-', deliveryNotePrefix: 'R18-B-D-', returnPrefix: 'R18-B-R-',
    ));
    await _raceProfiles(store, first, second, 'r18-a01-set008');
    final saved = store.runtime.profile.documentNumbering;
    expect(saved.invoicePrefix, anyOf('R18-A-', 'R18-B-'));
    final prefix = saved.invoicePrefix.startsWith('R18-A-') ? 'R18-A-' : 'R18-B-';
    expect(saved.quotePrefix, '${prefix}Q-');
    expect(saved.purchasePrefix, '${prefix}P-');
    expect(saved.deliveryNotePrefix, '${prefix}D-');
    expect(saved.returnPrefix, '${prefix}R-');
  });

  test('SET-015 winning negative-cash policy is the cash consumer policy', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(allowNegativeCashBalance: true);
    final second = initial.copyWith(allowNegativeCashBalance: false);
    await _raceProfiles(store, first, second, 'r18-a01-set015');
    expect(CashBalancePolicyService.allowNegativeCashBalance,
        store.runtime.profile.allowNegativeCashBalance);
  });

  test('SET-022 financial defaults and currencies remain one valid snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final active = initial.currencies.where((currency) => currency.isActive).toList();
    expect(active, isNotEmpty);
    final firstCurrencies = initial.currencies.map((currency) =>
        currency.copyWith(isActive: currency.code == active.first.code)).toList();
    final secondCurrencies = initial.currencies.map((currency) =>
        currency.copyWith(isActive: currency.code == active.last.code)).toList();
    final first = initial.copyWith(
      currencies: firstCurrencies,
      baseCurrency: active.first.code,
      currency: active.first.code,
      defaultProductCurrency: active.first.code,
      defaultSaleInvoiceCurrency: active.first.code,
      defaultSalePaymentCurrency: active.first.code,
    );
    final second = initial.copyWith(
      currencies: secondCurrencies,
      baseCurrency: active.last.code,
      currency: active.last.code,
      defaultProductCurrency: active.last.code,
      defaultSaleInvoiceCurrency: active.last.code,
      defaultSalePaymentCurrency: active.last.code,
    );
    await _raceProfiles(store, first, second, 'r18-a01-set022');
    final saved = store.runtime.profile;
    final activeCodes = saved.currencies.where((e) => e.isActive).map((e) => e.code).toSet();
    expect(activeCodes, contains(saved.baseCurrency));
    expect(activeCodes, contains(saved.defaultProductCurrency));
    expect(activeCodes, contains(saved.defaultSaleInvoiceCurrency));
    expect(activeCodes, contains(saved.defaultSalePaymentCurrency));
  });
}
