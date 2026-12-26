import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('profile fields survive same-store reload',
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

  test('branch configuration survives same-store reload',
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

  test('legal details and branding survive same-store reload',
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

  test('currency, defaults, and FX history survive same-store reload',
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
        baseCurrency: 'LBP',
        currencies: const [
          FinancialCurrency(code: 'USD', name: 'US Dollar', symbol: r'$',
              decimalPlaces: 2, cashDecimalPlaces: 2),
          FinancialCurrency(code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
              decimalPlaces: 0, cashDecimalPlaces: 0, isBase: true),
        ],
        usdToLbpRate: 90000,
        exchangeRates: <CurrencyExchangeRate>[rate],
      ),
    );

    final change = store.sync.changes.lastWhere(
      (item) => item.entityType == 'store_profile' && item.entityId == 'store',
    );
    expect(change.operation, 'update');
    expect(change.payload['baseCurrency'], 'LBP');
    final currencies = change.payload['currencies'] as List<dynamic>;
    final lbp = currencies.singleWhere((currency) => currency['code'] == 'LBP');
    expect(lbp['isBase'], isTrue);
    expect(change.payload['usdToLbpRate'], 90000);
    expect(change.payload['exchangeRates'], isA<List<dynamic>>());
    expect((change.payload['exchangeRates'] as List).single['rate'], 90000);
  });

  test('numbering defaults survive same-store reload',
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

  test('AUD-T01C-W14-SET-020-S-01 branch creation syncs and reloads once',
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

  test('AUD-T01C-W14-SET-002-P-01 AUD-T01C-W14-SET-022-P-01 settings permission denies currency/default changes',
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
    final persistedBefore = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    final persistedProfileBefore = persistedBefore.read<String>('value');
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
    expect(store.runtime.profile.defaultSaleInvoiceCurrency,
        before.defaultSaleInvoiceCurrency);
    expect(store.runtime.profile.defaultSalePaymentCurrency,
        before.defaultSalePaymentCurrency);
    expect(store.sync.changes.where((item) => item.entityType == 'store_profile'),
        isEmpty);
    final persistedAfter = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    expect(persistedAfter.read<String>('value'), persistedProfileBefore);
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
      final persisted = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durable = StoreProfile.fromJson(
        jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>,
      );
      final durableIsA = durable.name == 'Concurrent Store A';
      final durableIsB = durable.baseCurrency == 'LBP';
      expect(durableIsA != durableIsB, isTrue,
          reason: 'SQLite must contain one complete concurrent profile snapshot');
      expect(durableIsA ? durable.baseCurrency : durable.name,
          durableIsA ? initial.baseCurrency : initial.name);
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


  test(
    'AUD-T01C-W14-SET-002-S-01 AUD-T01C-W14-SET-003-S-01 AUD-T01C-W14-SET-004-S-01 AUD-T01C-W14-SET-005-S-01 AUD-T01C-W14-SET-008-S-01 AUD-T01C-W14-SET-022-S-01 store profile sync includes all settings payloads',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      const branch = OrganizationBranch(
        id: 'audit-w14-sync-all-branch', name: 'South Annex', code: 'S-02',
        address: 'Hill Road', phone: '555-222');
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          branches: const <OrganizationBranch>[branch],
          legalName: 'W14 Sync Legal',
          logoFileName: 'sync-logo.png',
          logoMimeType: 'image/png',
          logoDataBase64: 'c3luYy1sb2dv',
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'SYNC-I-',
            quotePrefix: 'SYNC-Q-',
            purchasePrefix: 'SYNC-P-',
            deliveryNotePrefix: 'SYNC-D-',
            returnPrefix: 'SYNC-R-',
          ),
          baseCurrency: 'USD',
          defaultProductCurrency: 'USD',
          defaultSaleInvoiceCurrency: 'LBP',
          defaultSalePaymentCurrency: 'USD',
        ),
      );

      final change = store.sync.changes.lastWhere(
        (item) => item.entityType == 'store_profile' && item.entityId == 'store',
      );
      expect((change.payload['branches'] as List).single['code'], 'S-02');
      expect(change.payload['legalName'], 'W14 Sync Legal');
      expect(change.payload['logoFileName'], 'sync-logo.png');
      expect(change.payload['logoDataBase64'], 'c3luYy1sb2dv');
      expect((change.payload['documentNumbering'] as Map)['invoicePrefix'],
          'SYNC-I-');
      expect(change.payload['baseCurrency'], 'USD');
      expect(change.payload['defaultSaleInvoiceCurrency'], 'LBP');
      expect(change.payload['defaultSalePaymentCurrency'], 'USD');
      final persistedEvent = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT operation, payload_json FROM sync_events
        WHERE entity_type = 'store_profile' AND entity_id = 'store'
        ORDER BY sequence DESC LIMIT 1
        ''',
      ).getSingle();
      expect(persistedEvent.read<String>('operation'), 'update');
      final persistedPayload = jsonDecode(
        persistedEvent.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect((persistedPayload['branches'] as List).single['code'], 'S-02');
      expect(persistedPayload['legalName'], 'W14 Sync Legal');
      expect(persistedPayload['logoFileName'], 'sync-logo.png');
      expect(persistedPayload['logoDataBase64'], 'c3luYy1sb2dv');
      expect(persistedPayload['defaultSaleInvoiceCurrency'], 'LBP');
    },
  );

  test(
    'AUD-T01C-W14-SET-003-C-01 AUD-T01C-W14-SET-004-C-01 AUD-T01C-W14-SET-005-C-01 AUD-T01C-W14-SET-007-C-01 AUD-T01C-W14-SET-008-C-01 AUD-T01C-W14-SET-020-C-01 AUD-T01C-W14-SET-022-C-01 concurrent edits preserve one complete profile snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final initial = store.runtime.profile;
      const branch = OrganizationBranch(
        id: 'audit-w14-concurrent-branch', name: 'East', code: 'E-02',
        address: 'East Road', phone: '555-222');
      final profileA = initial.copyWith(
        country: 'W14 winner A',
        legalName: 'Concurrent Legal A',
        logoFileName: 'concurrent-a.png',
        branches: const <OrganizationBranch>[branch],
        exchangeRates: <CurrencyExchangeRate>[
          CurrencyExchangeRate(
            id: 'audit-w14-concurrent-fx', fromCurrency: 'USD',
            toCurrency: 'LBP', rate: 92000,
            effectiveAt: DateTime.utc(2026, 1, 1)),
        ],
        documentNumbering: const DocumentNumberingSettings(
          invoicePrefix: 'CON-A-',
        ),
        defaultSaleInvoiceCurrency: 'LBP',
      );
      final profileB = initial.copyWith(country: 'W14 winner B');

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(profileA),
        store.runtime.updateStoreProfile(profileB),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile;
      final persistedRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persisted =
          jsonDecode(persistedRow.read<String>('value')) as Map<String, dynamic>;
      expect(persisted['country'], saved.country);
      expect(persisted['legalName'], saved.legalName);
      expect(persisted['logoFileName'], saved.logoFileName);
      expect(persisted['defaultSaleInvoiceCurrency'],
          saved.defaultSaleInvoiceCurrency);
      final persistedDocumentNumbering =
          persisted['documentNumbering'] as Map<String, dynamic>;
      expect(persistedDocumentNumbering['invoicePrefix'],
          saved.documentNumbering.invoicePrefix);
      expect(persisted['branches'], saved.branches.map((item) => item.toJson()).toList());
      if (saved.country == 'W14 winner A') {
        expect(saved.legalName, 'Concurrent Legal A');
        expect(saved.logoFileName, 'concurrent-a.png');
        expect(saved.branches.single.id, 'audit-w14-concurrent-branch');
        expect(saved.exchangeRateForDate('USD', 'LBP',
            effectiveAt: DateTime.utc(2026, 1, 2))?.rate, 92000);
        expect(saved.documentNumbering.invoicePrefix, 'CON-A-');
        expect(saved.defaultSaleInvoiceCurrency, 'LBP');
      } else {
        expect(saved.country, 'W14 winner B');
        expect(saved.legalName, initial.legalName);
        expect(saved.logoFileName, initial.logoFileName);
        expect(saved.branches, initial.branches);
        expect(saved.exchangeRates, initial.exchangeRates);
        expect(saved.documentNumbering.invoicePrefix,
            initial.documentNumbering.invoicePrefix);
        expect(saved.defaultSaleInvoiceCurrency,
            initial.defaultSaleInvoiceCurrency);
      }
    },
  );

  testWidgets(
    'AUD-T01C-M02-W3-SET-005-C-01 concurrent SettingsPage branding and general saves leave one complete durable profile',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-settings-race-manager',
          fullName: 'M02 W3 Settings Race Manager',
          username: 'm02-w3-settings-race-manager',
          passwordHash: '',
          roleId: 'm02-w3-settings-race-manager',
        ),
        currentRole: 'M02 W3 Settings Race Manager',
        permissions: <String>{AppPermission.settingsView, AppPermission.settingsManage},
        rememberLogin: false,
      );
      final initial = store.runtime.profile;
      const footerWinner = 'Concurrent branding footer witness';
      const storeNameWinner = 'Concurrent general profile witness';

      Widget settingsNavigator(String key) => Navigator(
            key: ValueKey<String>(key),
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => SettingsPage(
                store: store,
                onLocaleChanged: (_) {},
                onThemeModeChanged: (_) {},
                themeMode: ThemeMode.light,
              ),
            ),
          );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Row(
            children: <Widget>[
              Expanded(child: settingsNavigator('m02-settings-left')),
              const VerticalDivider(width: 1),
              Expanded(child: settingsNavigator('m02-settings-right')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage).first));
      final left = find.byKey(const ValueKey<String>('m02-settings-left'));
      final right = find.byKey(const ValueKey<String>('m02-settings-right'));
      final brandingCard = find.ancestor(
        of: find.descendant(
          of: left,
          matching: find.text(tr.text('organization_branding')),
        ),
        matching: find.byType(Card),
      );
      final generalCard = find.ancestor(
        of: find.descendant(
          of: right,
          matching: find.text(tr.text('organization_general')),
        ),
        matching: find.byType(Card),
      );
      final brandingEdit = find.descendant(
        of: brandingCard.first,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      final generalEdit = find.descendant(
        of: generalCard.first,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      await tester.ensureVisible(brandingEdit);
      await tester.tap(brandingEdit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(generalEdit);
      await tester.tap(generalEdit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final brandingDialog = find.ancestor(
        of: find.text(tr.text('organization_branding')),
        matching: find.byType(AlertDialog),
      );
      final generalDialog = find.ancestor(
        of: find.text(tr.text('organization_general')),
        matching: find.byType(AlertDialog),
      );
      await tester.enterText(
        find.descendant(of: brandingDialog.first, matching: find.byType(TextField)),
        footerWinner,
      );
      await tester.enterText(
        find.descendant(of: generalDialog.first, matching: find.byType(TextField)).first,
        storeNameWinner,
      );
      final brandingSave = find.descendant(
        of: brandingDialog.first,
        matching: find.widgetWithText(FilledButton, tr.text('save')),
      );
      final generalSave = find.descendant(
        of: generalDialog.first,
        matching: find.widgetWithText(FilledButton, tr.text('save')),
      );

      // Hold the real SQLite connection transaction open so neither profile
      // save can finish its durable write while the second SettingsPage action
      // is submitted. Both immediate cache postimages must be observed first.
      final database = SqliteMigrationManager.database!;
      final transactionEntered = Completer<void>();
      final releaseTransaction = Completer<void>();
      final heldTransaction = database.transaction(() async {
        transactionEntered.complete();
        await releaseTransaction.future;
      });
      await transactionEntered.future;
      try {
        await tester.tap(brandingSave);
        expect(store.runtime.profile.footerNote, footerWinner);
        expect(find.text(tr.text('store_profile_updated')), findsNothing);
        await tester.tap(generalSave);
        expect(store.runtime.profile.name, storeNameWinner);
        expect(store.runtime.profile.footerNote, initial.footerNote);
        expect(find.text(tr.text('store_profile_updated')), findsNothing);
      } finally {
        if (!releaseTransaction.isCompleted) releaseTransaction.complete();
        await heldTransaction;
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final profileRow = await database
          .customSelect(
            "SELECT value FROM settings WHERE key = 'store_profile_v5'",
          )
          .getSingle();
      final durable = StoreProfile.fromJson(
        jsonDecode(profileRow.read<String>('value')) as Map<String, dynamic>,
      );
      final brandingWon = durable.name == initial.name &&
          durable.footerNote == footerWinner;
      final generalWon = durable.name == storeNameWinner &&
          durable.footerNote == initial.footerNote;
      expect(brandingWon || generalWon, isTrue);
      expect(store.runtime.profile.name, durable.name);
      expect(store.runtime.profile.footerNote, durable.footerNote);
    },
  );

  test('store identity is stable after same-store reload',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final storeId = store.runtime.identity.storeId;
    final deviceId = store.runtime.identity.deviceId;
    expect(storeId, isNotEmpty);
    expect(deviceId, isNotEmpty);

    await store.runtime.reloadAllAfterDatabaseChange();

    expect(store.runtime.identity.storeId, storeId);
    expect(store.runtime.identity.deviceId, deviceId);
  });


  test(
    'AUD-T01C-W14-SET-002-I-01 AUD-T01C-W14-SET-003-I-01 AUD-T01C-W14-SET-004-I-01 AUD-T01C-W14-SET-005-I-01 AUD-T01C-W14-SET-007-I-01 AUD-T01C-W14-SET-008-I-01 AUD-T01C-W14-SET-020-I-01 AUD-T01C-W14-SET-022-I-01 invalid persisted profile values fall back safely',
    () {
      final profile = StoreProfile.fromJson(<String, dynamic>{
        'baseCurrency': 'NO-SUCH-CURRENCY',
        'currency': 'NO-SUCH-CURRENCY',
        'usdToLbpRate': -1,
        'priceDisplayMode': 'unrecognized-mode',
        'defaultProductCurrency': 'EUR',
        'defaultSaleInvoiceCurrency': 'EUR',
        'defaultSalePaymentCurrency': 'EUR',
        'priceStorageDecimals': 99,
        'documentNumbering': <String, dynamic>{},
        'branches': <Map<String, dynamic>>[
          <String, dynamic>{'id': 'blank-branch', 'name': '   '},
          <String, dynamic>{'id': 'valid-branch', 'name': 'North'},
        ],
      });

      expect(profile.name, 'Ventio');
      expect(profile.baseCurrency, 'USD');
      expect(profile.currency, 'USD');
      expect(profile.currencyByCode('USD').isBase, isTrue);
      expect(profile.usdToLbpRate, 89500);
      expect(profile.defaultProductCurrency, 'USD');
      expect(profile.defaultSaleInvoiceCurrency, 'USD');
      expect(profile.defaultSalePaymentCurrency, 'USD');
      expect(profile.priceDisplayMode, 'default');
      expect(profile.priceStorageDecimals, 6);
      expect(profile.documentNumbering.invoicePrefix, 'INV-');
      expect(profile.branches, hasLength(1));
      expect(profile.branches.single.id, 'valid-branch');
    },
  );

  test(
    'AUD-T01C-M02-W3-SET-005-I-01 malformed legacy logo data keeps a stable content id',
    () {
      const malformedLogoData = 'legacy-logo-payload?';
      final expectedAssetId =
          'logo_${sha256.convert(utf8.encode(malformedLogoData))}';
      final profile = StoreProfile.fromJson(<String, dynamic>{
        'logoDataBase64': malformedLogoData,
        'logoFileName': 'legacy-brand-mark.png',
        'logoMimeType': 'image/png',
      });
      final reloadedProfile = StoreProfile.fromJson(profile.toJson());

      expect(profile.logoDataBase64, malformedLogoData);
      expect(profile.logoAssetId, expectedAssetId);
      expect(reloadedProfile.logoDataBase64, malformedLogoData);
      expect(reloadedProfile.logoAssetId, expectedAssetId);
      expect(profile.logoFileName, 'legacy-brand-mark.png');
      expect(profile.logoMimeType, 'image/png');
    },
  );


  test(
    'AUD-T01C-W14-SET-022-X-01 financial default currency selects the pricing override',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          baseCurrency: 'USD',
          currencies: const <FinancialCurrency>[
            FinancialCurrency(code: 'USD', name: 'US Dollar', symbol: r'$',
                decimalPlaces: 2, cashDecimalPlaces: 2),
            FinancialCurrency(code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
                decimalPlaces: 0, cashDecimalPlaces: 0),
          ],
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'audit-w14-default-price-fx', fromCurrency: 'USD',
              toCurrency: 'LBP', rate: 90000,
              effectiveAt: DateTime.utc(2020), source: 'W14 fixed fixture'),
          ],
          defaultSaleInvoiceCurrency: 'LBP',
        ),
      );
      final product = support.phase5Product(
        id: 'audit-w14-default-price', code: 'AUD-W14-DEFAULT-PRICE',
        stock: 1, price: 10, cost: 4);
      await store.catalog.addOrUpdateProduct(product);
      final basePrice = store.catalog.productPriceFor(product.id, 'retail')!;
      await store.catalog.setProductPriceOverride(
        productPriceId: basePrice.id,
        currencyCode: 'LBP',
        amount: 1800000,
      );

      // Independent oracle: LBP 1,800,000 / 90,000 LBP per USD = USD 20.
      expect(store.catalog.defaultProductUsdPrice(product), 20);

      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(defaultSaleInvoiceCurrency: 'USD'),
      );
      // With USD as the configured invoice currency, no LBP override applies;
      // the stored USD base price is 10.
      expect(store.catalog.defaultProductUsdPrice(product), 10);
    },
  );


  test(
    'AUD-T01C-W14-SET-003-X-01 AUD-T01C-W14-SET-004-X-01 AUD-T01C-W14-SET-005-X-01 AUD-T01C-W14-SET-008-X-01 AUD-T01C-W14-SET-020-X-01 posted sales freeze store configuration used at posting',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const branch = OrganizationBranch(
        id: 'audit-w14-snapshot-branch', name: 'Snapshot branch', code: 'SNAP',
        address: 'Snapshot Road', phone: '555-101');
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          legalName: 'Snapshot Legal Name',
          tradeName: 'Snapshot Trade Name',
          logoDataBase64: 'c25hcHNob3QtbG9nbw==',
          logoFileName: 'snapshot.png',
          branches: const <OrganizationBranch>[branch],
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'FROZEN-',
          ),
          defaultSaleInvoiceCurrency: 'LBP',
        ),
      );
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-w14-snapshot-product', code: 'AUD-W14-SNAPSHOT',
        stock: 1, price: 10, cost: 4));
      final sale = await store.commerce.createSale(
        customerName: 'Snapshot customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'LBP',
        items: const <SaleItem>[
          SaleItem(productId: 'audit-w14-snapshot-product',
              productName: 'Snapshot item', quantity: 1, unitPrice: 10),
        ],
      );

      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          legalName: 'Later Legal Name',
          tradeName: 'Later Trade Name',
          logoFileName: 'later.png',
          branches: const <OrganizationBranch>[],
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'LATER-',
          ),
          defaultSaleInvoiceCurrency: 'USD',
        ),
      );
      final frozen = sale.postedSnapshot!.frozenStoreProfile;
      expect(frozen.legalName, 'Snapshot Legal Name');
      expect(frozen.tradeName, 'Snapshot Trade Name');
      expect(frozen.logoFileName, 'snapshot.png');
      expect(frozen.branches.single.code, 'SNAP');
      expect(frozen.documentNumbering.invoicePrefix, 'FROZEN-');
      expect(frozen.defaultSaleInvoiceCurrency, 'LBP');
      expect(store.runtime.profile.legalName, 'Later Legal Name');
      expect(store.runtime.profile.branches, isEmpty);
    },
  );


  test(
    'AUD-T01C-W14-SET-001-I-01 setup identity replaces foreign device id and repairs token',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final localDeviceId = store.runtime.identity.deviceId;
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(
          storeId: 'audit-w14-identity-boundary',
          deviceId: 'foreign-device-id',
          deviceToken: '   ',
        ),
      );

      expect(store.runtime.identity.storeId, 'audit-w14-identity-boundary');
      expect(store.runtime.identity.deviceId, localDeviceId);
      expect(store.runtime.identity.deviceToken, isNotEmpty);
    },
  );

  test(
    'AUD-T01C-W14-SET-001-RI-01 AUD-T01C-W14-SET-001-S-01 replaying setup identity keeps the same effective identity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final requested = store.runtime.identity.copyWith(
        storeId: 'audit-w14-replayed-identity',
        branchId: 'main',
        deviceToken: 'audit-w14-stable-token',
      );

      await store.runtime.updateIdentityDuringSetup(requested);
      await store.runtime.updateIdentityDuringSetup(requested);
      await store.runtime.reloadAllAfterDatabaseChange();

      expect(store.runtime.identity.storeId, 'audit-w14-replayed-identity');
      expect(store.runtime.identity.branchId, 'main');
      expect(store.runtime.identity.deviceToken, 'audit-w14-stable-token');
      expect(store.sync.changes.where((item) => item.entityType == 'app_identity'),
          isEmpty);
    },
  );

  test(
    'AUD-T01C-W14-SET-001-C-01 concurrent setup identities persist one complete identity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final initial = store.runtime.identity;
      final identityA = initial.copyWith(
        storeId: 'audit-w14-store-a', branchId: 'branch-a',
        deviceToken: 'audit-w14-token-a');
      final identityB = initial.copyWith(
        storeId: 'audit-w14-store-b', branchId: 'branch-b',
        deviceToken: 'audit-w14-token-b');

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateIdentityDuringSetup(identityA),
        store.runtime.updateIdentityDuringSetup(identityB),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final identity = store.runtime.identity;
      expect(
        (identity.storeId == 'audit-w14-store-a' &&
                identity.branchId == 'branch-a' &&
                identity.deviceToken == 'audit-w14-token-a') ||
            (identity.storeId == 'audit-w14-store-b' &&
                identity.branchId == 'branch-b' &&
                identity.deviceToken == 'audit-w14-token-b'),
        isTrue,
      );
    },
  );

  test(
    'AUD-T01C-W14-SET-001-FA-01 unsafe setup role transition leaves host identity intact',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(deviceRole: DeviceRole.host),
      );
      final hostIdentity = store.runtime.identity;
      await expectLater(
        store.runtime.updateIdentityDuringSetup(
          hostIdentity.copyWith(
            deviceRole: DeviceRole.client,
            syncMode: SyncMode.directConnected,
            activeSyncTransport: 'direct',
          ),
        ),
        throwsStateError,
      );
      expect(store.runtime.identity.deviceRole, DeviceRole.host);
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.identity.deviceRole, DeviceRole.host);
      expect(store.runtime.identity.storeId, hostIdentity.storeId);
    },
  );


  test(
    'AUD-T01C-W14-SET-002-RI-01 AUD-T01C-W14-SET-003-RI-01 AUD-T01C-W14-SET-004-RI-01 AUD-T01C-W14-SET-005-RI-01 AUD-T01C-W14-SET-006-RI-01 AUD-T01C-W14-SET-007-RI-01 AUD-T01C-W14-SET-008-RI-01 AUD-T01C-W14-SET-020-RI-01 AUD-T01C-W14-SET-022-RI-01 replaying profile configuration retains one logical setting value',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final next = store.runtime.profile.copyWith(
        name: 'W14 Replay Store',
        legalName: 'W14 Replay Legal',
        logoFileName: 'w14-replay.png',
        branches: const <OrganizationBranch>[
          OrganizationBranch(id: 'w14-replay-branch', name: 'Replay', code: 'R'),
        ],
        currencies: const <FinancialCurrency>[
          FinancialCurrency(code: 'USD', name: 'US Dollar', symbol: r'$',
              decimalPlaces: 2, cashDecimalPlaces: 2, isBase: true),
          FinancialCurrency(code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
              decimalPlaces: 0, cashDecimalPlaces: 0),
        ],
        baseCurrency: 'USD',
        exchangeRates: <CurrencyExchangeRate>[
          CurrencyExchangeRate(
            id: 'w14-replay-rate', fromCurrency: 'USD', toCurrency: 'LBP',
            rate: 90000, effectiveAt: DateTime.utc(2026, 1, 1)),
        ],
        documentNumbering: const DocumentNumberingSettings(
          invoicePrefix: 'REPLAY-',
        ),
        defaultSaleInvoiceCurrency: 'LBP',
      );

      await store.runtime.updateStoreProfile(next);
      await store.runtime.updateStoreProfile(next);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile;
      expect(saved.name, 'W14 Replay Store');
      expect(saved.legalName, 'W14 Replay Legal');
      expect(saved.logoFileName, 'w14-replay.png');
      expect(saved.branches, hasLength(1));
      expect(saved.branches.single.id, 'w14-replay-branch');
      expect(saved.currencyByCode('LBP').code, 'LBP');
      expect(saved.currencies.where((item) => item.code == 'LBP'), hasLength(1));
      expect(saved.exchangeRates.where((item) => item.id == 'w14-replay-rate'),
          hasLength(1));
      expect(saved.documentNumbering.invoicePrefix, 'REPLAY-');
      expect(saved.defaultSaleInvoiceCurrency, 'LBP');
      expect(
        store.sync.changes.where((item) => item.entityType == 'store_profile'),
        hasLength(1),
        reason: 'replaying the same profile update must not enqueue a duplicate store-profile change',
      );
    },
  );

  test(
    'AUD-T01C-W14-SET-002-FA-01 AUD-T01C-W14-SET-003-FA-01 AUD-T01C-W14-SET-004-FA-01 AUD-T01C-W14-SET-005-FA-01 AUD-T01C-W14-SET-006-FA-01 AUD-T01C-W14-SET-007-FA-01 AUD-T01C-W14-SET-008-FA-01 AUD-T01C-W14-SET-020-FA-01 AUD-T01C-W14-SET-022-FA-01 injected store-profile persistence failure leaves profile unchanged',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      const trigger = 'audit_w14_fail_store_profile';
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN SELECT RAISE(ABORT, 'W14 injected store profile failure'); END;
      ''');
      final before = store.runtime.profile;
      final persistedBefore = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfileBefore = persistedBefore.read<String>('value');

      await expectLater(
        store.runtime.updateStoreProfile(before.copyWith(
          name: 'Must Roll Back',
          legalName: 'Must Roll Back Legal',
          logoFileName: 'must-rollback.png',
          baseCurrency: 'LBP',
          currencies: before.currencies
              .map((item) => item.copyWith(isBase: item.code == 'LBP'))
              .toList(growable: false),
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'w14-failing-rate', fromCurrency: 'USD', toCurrency: 'LBP',
              rate: 93000, effectiveAt: DateTime.utc(2026, 1, 1)),
          ],
          branches: const <OrganizationBranch>[
            OrganizationBranch(id: 'must-rollback', name: 'Must roll back'),
          ],
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'ROLLBACK-',
          ),
          defaultSaleInvoiceCurrency: 'LBP',
        )),
        throwsA(anything),
      );
      await db.customStatement('DROP TRIGGER IF EXISTS $trigger');

      expect(store.runtime.profile.name, before.name);
      expect(store.runtime.profile.legalName, before.legalName);
      expect(store.runtime.profile.logoFileName, before.logoFileName);
      expect(store.runtime.profile.baseCurrency, before.baseCurrency);
      expect(store.runtime.profile.currencies, before.currencies);
      expect(store.runtime.profile.exchangeRates, before.exchangeRates);
      expect(store.runtime.profile.branches, before.branches);
      expect(store.runtime.profile.documentNumbering.invoicePrefix,
          before.documentNumbering.invoicePrefix);
      expect(store.runtime.profile.defaultSaleInvoiceCurrency,
          before.defaultSaleInvoiceCurrency);
      expect(store.sync.changes.where((item) => item.entityType == 'store_profile'),
          isEmpty);
      final persistedAfterFailure = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(persistedAfterFailure.read<String>('value'), persistedProfileBefore);
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.profile.name, before.name);
    },
  );


  test(
    'AUD-T01C-W14-SET-001-R-02 AUD-T01C-W14-SET-002-R-02 AUD-T01C-W14-SET-003-R-02 AUD-T01C-W14-SET-004-R-02 AUD-T01C-W14-SET-005-R-02 AUD-T01C-W14-SET-006-R-02 AUD-T01C-W14-SET-007-R-02 AUD-T01C-W14-SET-008-R-02 AUD-T01C-W14-SET-020-R-02 AUD-T01C-W14-SET-022-R-02 settings persist after closing SQLite and constructing a fresh AppStore',
    () async {
      final original = await support.readyPhase5SqliteStore();
      final originalIdentity = original.runtime.identity.copyWith(
        storeId: 'audit-w14-reopen-store',
        branchId: 'audit-w14-reopen-branch',
        deviceToken: 'audit-w14-reopen-token',
      );
      const branch = OrganizationBranch(
        id: 'audit-w14-reopen-profile-branch', name: 'Reopened Annex',
        code: 'REOPEN', address: '18 Cedar Road', phone: '555-118');
      await original.runtime.updateStoreProfile(
        original.runtime.profile.copyWith(
          name: 'Reopened Market',
          legalName: 'Reopened Legal SAL',
          logoDataBase64: 'cmVvcGVuLWxvZ28=',
          logoFileName: 'reopened.png',
          branches: const <OrganizationBranch>[branch],
          baseCurrency: 'USD',
          currencies: const <FinancialCurrency>[
            FinancialCurrency(code: 'USD', name: 'US Dollar', symbol: r'$',
                decimalPlaces: 2, cashDecimalPlaces: 2, isBase: true),
            FinancialCurrency(code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
                decimalPlaces: 0, cashDecimalPlaces: 0),
          ],
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'audit-w14-reopen-rate', fromCurrency: 'USD',
              toCurrency: 'LBP', rate: 91000,
              effectiveAt: DateTime.utc(2026, 1, 1)),
          ],
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'REOPEN-',
          ),
          defaultProductCurrency: 'LBP',
          defaultSaleInvoiceCurrency: 'LBP',
          defaultSalePaymentCurrency: 'USD',
        ),
      );
      await original.runtime.updateIdentityDuringSetup(originalIdentity);
      await original.runtime.prepareForShutdown();
      await SqliteMigrationManager.shutdown();

      final status =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      final reopened = AppStore();
      try {
        await reopened.runtime.initialize();

        expect(reopened.runtime.profile.name, 'Reopened Market');
        expect(reopened.runtime.profile.legalName, 'Reopened Legal SAL');
        expect(reopened.runtime.profile.logoFileName, 'reopened.png');
        expect(reopened.runtime.profile.logoDataBase64, 'cmVvcGVuLWxvZ28=');
        expect(reopened.runtime.profile.branches.single.code, 'REOPEN');
        expect(reopened.runtime.profile.baseCurrency, 'USD');
        expect(reopened.runtime.profile.currencyByCode('LBP').code, 'LBP');
        expect(reopened.runtime.profile.exchangeRateForDate('USD', 'LBP',
            effectiveAt: DateTime.utc(2026, 1, 2))?.rate, 91000);
        expect(reopened.runtime.profile.documentNumbering.invoicePrefix,
            'REOPEN-');
        expect(reopened.runtime.profile.defaultProductCurrency, 'LBP');
        expect(reopened.runtime.profile.defaultSaleInvoiceCurrency, 'LBP');
        expect(reopened.runtime.profile.defaultSalePaymentCurrency, 'USD');
        expect(reopened.runtime.identity.storeId, 'audit-w14-reopen-store');
        expect(reopened.runtime.identity.branchId, 'audit-w14-reopen-branch');
        expect(reopened.runtime.identity.deviceToken, 'audit-w14-reopen-token');
      } finally {
        await reopened.runtime.prepareForShutdown();
        reopened.dispose();
      }
    },
  );

}
