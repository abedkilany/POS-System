import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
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

  test(
    'AUD-T01C-W14-SET-003-P-01 AUD-T01C-W14-SET-004-P-01 AUD-T01C-W14-SET-005-P-01 AUD-T01C-W14-SET-006-P-01 AUD-T01C-W14-SET-007-P-01 AUD-T01C-W14-SET-008-P-01 AUD-T01C-W14-SET-020-P-01 settings permission gates each profile action',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-w14-no-settings',
          fullName: 'No settings user',
          username: 'audit-w14-no-settings',
          passwordHash: '',
          roleId: 'audit-w14-no-settings-role',
        ),
        currentRole: 'audit-w14-no-settings-role',
        permissions: <String>{},
        rememberLogin: false,
      );
      final before = store.runtime.profile;

      await expectLater(
        store.runtime.updateStoreProfile(before.copyWith(name: 'Denied name')),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(before.copyWith(
          branches: const [OrganizationBranch(
            id: 'denied-branch', name: 'Denied', code: 'NOPE',
            address: '', phone: '')],
        )),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(
          before.copyWith(legalName: 'Denied legal name')),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(
          before.copyWith(logoFileName: 'denied.png')),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(
          before.copyWith(baseCurrency: 'LBP')),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(
          before.copyWith(usdToLbpRate: 99000)),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(before.copyWith(
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'DENIED-',
          ),
        )),
        throwsStateError,
      );
      await expectLater(
        store.runtime.updateStoreProfile(before.copyWith(
          branches: const [OrganizationBranch(
            id: 'denied-create', name: 'Created', code: 'NEW',
            address: '', phone: '')],
        )),
        throwsStateError,
      );

      expect(store.runtime.profile.name, before.name);
      expect(store.runtime.profile.branches, before.branches);
      expect(store.runtime.profile.legalName, before.legalName);
      expect(store.runtime.profile.logoFileName, before.logoFileName);
      expect(store.runtime.profile.baseCurrency, before.baseCurrency);
      expect(store.runtime.profile.usdToLbpRate, before.usdToLbpRate);
      expect(store.runtime.profile.documentNumbering.invoicePrefix,
          before.documentNumbering.invoicePrefix);
      expect(store.sync.changes.where((item) => item.entityType == 'store_profile'),
          isEmpty);
    },
  );

  test('AUD-T01C-W14-SET-006-I-01 currency input bounds are normalized', () {
    final currency = FinancialCurrency.fromJson(const <String, dynamic>{
      'code': ' lbp ',
      'name': '  Lebanese Pound  ',
      'symbol': '  LBP  ',
      'decimalPlaces': 99,
      'cashDecimalPlaces': -2,
      'roundingMethod': 'unknown',
    });

    expect(currency.code, 'LBP');
    expect(currency.name, 'Lebanese Pound');
    expect(currency.symbol, 'LBP');
    expect(currency.decimalPlaces, 6);
    expect(currency.cashDecimalPlaces, 0);
    expect(currency.roundingMethod, 'nearest');
  });


  test(
    'AUD-T01C-W14-SET-006-X-01 AUD-T01C-W14-SET-007-X-01 configured currency rate changes sale posting',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          baseCurrency: 'USD',
          currency: 'USD',
          currencies: const <FinancialCurrency>[
            FinancialCurrency(
              code: 'USD', name: 'US Dollar', symbol: r'$',
              decimalPlaces: 2, cashDecimalPlaces: 2),
            FinancialCurrency(
              code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
              decimalPlaces: 0, cashDecimalPlaces: 0),
          ],
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'audit-w14-sale-usd-lbp',
              fromCurrency: 'USD',
              toCurrency: 'LBP',
              rate: 90000,
              effectiveAt: DateTime.utc(2020),
              source: 'W14 fixed fixture',
            ),
          ],
        ),
      );
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-w14-fx-sale-item',
        code: 'AUD-W14-FX-ITEM',
        stock: 1,
        price: 10,
        cost: 4,
      ));

      final sale = await store.commerce.createSale(
        customerName: 'W14 exchange-rate customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'LBP',
        items: const <SaleItem>[
          SaleItem(
            productId: 'audit-w14-fx-sale-item',
            productName: 'W14 exchange-rate item',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      // Independent oracle: one item at USD 10 times the configured
      // 90,000 LBP/USD gives LBP 900,000, with zero discount.
      expect(sale.invoiceCurrency, 'LBP');
      expect(sale.total, 900000);
      expect(sale.baseCurrency, 'USD');
      expect(sale.baseAmount, 10);
    },
  );

  test(
    'AUD-T01C-W14-SET-002-C-01 AUD-T01C-W14-SET-006-C-01 concurrent profile writes do not persist a hybrid profile',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final initial = store.runtime.profile;
      final profileA = initial.copyWith(name: 'Concurrent Store A');
      final profileB = initial.copyWith(baseCurrency: 'LBP');

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(profileA),
        store.runtime.updateStoreProfile(profileB),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile;
      final isA = saved.name == 'Concurrent Store A';
      final isB = saved.baseCurrency == 'LBP';
      expect(isA != isB, isTrue,
          reason: 'one complete serialized profile update must win; fields from concurrent snapshots must not combine');
      expect(isA ? saved.baseCurrency : saved.name,
          isA ? initial.baseCurrency : initial.name);
    },
  );

}
