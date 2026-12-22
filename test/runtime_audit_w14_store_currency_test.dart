import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W14-SET-002-R-01 profile fields survive a SQLite reload',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final next = store.runtime.profile.copyWith(
      name: 'Northwind Market',
      phone: '+961 1 555 012',
      address: '12 Cedar Avenue',
      email: 'office@northwind.test',
      legalName: 'Northwind Trading SAL',
      tradeName: 'Northwind',
      vatNumber: 'VAT-2041',
      taxRegistrationNumber: 'TR-2041',
      commercialRegisterNumber: 'CR-2041',
      country: 'Lebanon',
      governorate: 'Beirut',
      city: 'Beirut',
    );

    await store.runtime.updateStoreProfile(next);
    await store.runtime.reloadAllAfterDatabaseChange();

    final saved = store.runtime.profile;
    expect(saved.name, 'Northwind Market');
    expect(saved.phone, '+961 1 555 012');
    expect(saved.address, '12 Cedar Avenue');
    expect(saved.email, 'office@northwind.test');
    expect(saved.legalName, 'Northwind Trading SAL');
    expect(saved.tradeName, 'Northwind');
    expect(saved.vatNumber, 'VAT-2041');
    expect(saved.taxRegistrationNumber, 'TR-2041');
    expect(saved.commercialRegisterNumber, 'CR-2041');
    expect(saved.country, 'Lebanon');
    expect(saved.governorate, 'Beirut');
    expect(saved.city, 'Beirut');
  });

  test('AUD-T01C-W14-SET-003-R-01 branch configuration persists by identity',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const branch = OrganizationBranch(
      id: 'audit-w14-beirut-02',
      name: 'Beirut Annex',
      code: 'BEI-02',
      address: '8 Hamra Street',
      phone: '+961 1 555 022',
      isActive: true,
    );

    await store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(branches: const [branch]),
    );
    await store.runtime.reloadAllAfterDatabaseChange();

    expect(store.runtime.profile.branches, hasLength(1));
    expect(store.runtime.profile.branches.single.id, 'audit-w14-beirut-02');
    expect(store.runtime.profile.branches.single.name, 'Beirut Annex');
    expect(store.runtime.profile.branches.single.code, 'BEI-02');
    expect(store.runtime.profile.branches.single.address, '8 Hamra Street');
    expect(store.runtime.profile.branches.single.phone, '+961 1 555 022');
  });

  test('AUD-T01C-W14-SET-004-R-01 legal details and AUD-T01C-W14-SET-005-R-01 branding persist',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
      legalName: 'Cedar Retail LLC',
      tradeName: 'Cedar Corner',
      vatNumber: 'LB-7781',
      taxRegistrationNumber: 'TAX-7781',
      commercialRegisterNumber: 'REG-7781',
      logoDataBase64: 'd2ViLWxvZ28=',
      logoFileName: 'cedar-logo.png',
      logoMimeType: 'image/png',
    ));
    await store.runtime.reloadAllAfterDatabaseChange();

    final saved = store.runtime.profile;
    expect(saved.legalName, 'Cedar Retail LLC');
    expect(saved.tradeName, 'Cedar Corner');
    expect(saved.vatNumber, 'LB-7781');
    expect(saved.taxRegistrationNumber, 'TAX-7781');
    expect(saved.commercialRegisterNumber, 'REG-7781');
    expect(saved.logoDataBase64, 'd2ViLWxvZ28=');
    expect(saved.logoFileName, 'cedar-logo.png');
    expect(saved.logoMimeType, 'image/png');
  });

  test('AUD-T01C-W14-SET-006-R-01 currency, defaults, and FX history persist',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final effectiveAt = DateTime.utc(2026, 6, 1);
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
      currency: 'LBP',
      baseCurrency: 'LBP',
      usdToLbpRate: 89500,
      currencies: const [
        FinancialCurrency(
          code: 'USD', name: 'US Dollar', symbol: r'$',
          decimalPlaces: 2, cashDecimalPlaces: 2, isBase: false),
        FinancialCurrency(
          code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
          decimalPlaces: 0, cashDecimalPlaces: 0, isBase: true),
      ],
      exchangeRates: [
        CurrencyExchangeRate(
          id: 'audit-w14-usd-lbp-20260601',
          fromCurrency: 'USD', toCurrency: 'LBP', rate: 89500,
          effectiveAt: effectiveAt, source: 'manual', note: 'audit fixture'),
      ],
      defaultProductCurrency: 'LBP',
      defaultSaleInvoiceCurrency: 'USD',
      defaultSalePaymentCurrency: 'LBP',
    ));
    await store.runtime.reloadAllAfterDatabaseChange();

    final saved = store.runtime.profile;
    expect(saved.baseCurrency, 'LBP');
    expect(saved.currency, 'LBP');
    expect(saved.currencyByCode('LBP').isBase, isTrue);
    expect(saved.defaultProductCurrency, 'LBP');
    expect(saved.defaultSaleInvoiceCurrency, 'USD');
    expect(saved.defaultSalePaymentCurrency, 'LBP');
    expect(saved.exchangeRateForDate('USD', 'LBP',
        effectiveAt: DateTime.utc(2026, 6, 30))?.rate, 89500);
  });

  test('AUD-T01C-W14-SET-006-S-01 and AUD-T01C-W14-SET-007-S-01 rate edits reach store sync payload',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    final rate = CurrencyExchangeRate(
      id: 'audit-w14-usd-lbp-sync',
      fromCurrency: 'USD',
      toCurrency: 'LBP',
      rate: 90000,
      effectiveAt: DateTime.utc(2026, 7, 1),
      source: 'manual',
    );
    await store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(
        usdToLbpRate: 90000,
        exchangeRates: const [rate],
      ),
    );

    final change = store.sync.changes.lastWhere(
      (item) => item.entityType == 'store_profile' && item.entityId == 'store',
    );
    expect(change.operation, 'update');
    expect(change.payload['usdToLbpRate'], 90000);
    expect(change.payload['exchangeRates'], isA<List<dynamic>>());
    expect((change.payload['exchangeRates'] as List).single['rate'], 90000);
  });

  test('AUD-T01C-W14-SET-008-R-01 numbering defaults survive persistence',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
      documentNumbering: const DocumentNumberingSettings(
        invoicePrefix: 'INV-26-',
        quotePrefix: 'Q-26-',
        purchasePrefix: 'PO-26-',
        deliveryNotePrefix: 'DN-26-',
        returnPrefix: 'RT-26-',
      ),
    ));
    await store.runtime.reloadAllAfterDatabaseChange();

    final numbering = store.runtime.profile.documentNumbering;
    expect(numbering.invoicePrefix, 'INV-26-');
    expect(numbering.quotePrefix, 'Q-26-');
    expect(numbering.purchasePrefix, 'PO-26-');
    expect(numbering.deliveryNotePrefix, 'DN-26-');
    expect(numbering.returnPrefix, 'RT-26-');
  });

  test('AUD-T01C-W14-SET-020-R-01 and AUD-T01C-W14-SET-020-S-01 branch creation syncs and reloads once',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    const branch = OrganizationBranch(
      id: 'audit-w14-branch-sync',
      name: 'Tripoli',
      code: 'TRP',
      address: 'Market Road',
      phone: '+961 6 555 030',
    );

    await store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(branches: const [branch]),
    );
    await store.runtime.reloadAllAfterDatabaseChange();

    expect(store.runtime.profile.branches.single.id, 'audit-w14-branch-sync');
    final matching = store.sync.changes.where(
      (item) => item.entityType == 'store_profile' && item.entityId == 'store',
    );
    expect(matching, hasLength(1));
    expect((matching.single.payload['branches'] as List).single['code'], 'TRP');
  });

  test('AUD-T01C-W14-SET-022-P-01 settings permission denies currency/default changes',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'audit-w14-viewer',
        fullName: 'Audit viewer',
        username: 'audit-w14-viewer',
        passwordHash: '',
        roleId: 'audit-w14-no-role',
      ),
      currentRole: 'audit-w14-no-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    final before = store.runtime.profile;
    await expectLater(
      store.runtime.updateStoreProfile(before.copyWith(
        baseCurrency: 'LBP',
        defaultProductCurrency: 'LBP',
        defaultSaleInvoiceCurrency: 'LBP',
        defaultSalePaymentCurrency: 'LBP',
      )),
      throwsStateError,
    );
    expect(store.runtime.profile.baseCurrency, before.baseCurrency);
    expect(store.runtime.profile.defaultProductCurrency,
        before.defaultProductCurrency);
    expect(store.sync.changes.where((item) => item.entityType == 'store_profile'),
        isEmpty);
  });
}
