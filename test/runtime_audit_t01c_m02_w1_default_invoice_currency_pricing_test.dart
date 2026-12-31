import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _localizedSettingsPage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SET-022-X-01 invoice currency setting selects product price override',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          baseCurrency: 'USD',
          currency: 'USD',
          currencies: const <FinancialCurrency>[
            FinancialCurrency(
              code: 'USD',
              name: 'US Dollar',
              symbol: r'$',
              decimalPlaces: 2,
              cashDecimalPlaces: 2,
              isBase: true,
            ),
            FinancialCurrency(
              code: 'LBP',
              name: 'Lebanese Pound',
              symbol: 'LBP',
              decimalPlaces: 0,
              cashDecimalPlaces: 0,
            ),
          ],
          exchangeRates: <CurrencyExchangeRate>[
            CurrencyExchangeRate(
              id: 'm02-w1-set022-usd-lbp',
              fromCurrency: 'USD',
              toCurrency: 'LBP',
              rate: 90000,
              effectiveAt: DateTime.utc(2020),
              source: 'M02 W1 fixed fixture',
            ),
          ],
          defaultProductCurrency: 'USD',
          defaultSaleInvoiceCurrency: 'USD',
        ),
      );
      final product = support.phase5Product(
        id: 'm02-w1-set022-product',
        code: 'M02-W1-SET022',
        name: 'SET-022 currency pricing product',
        stock: 1,
        price: 10,
        cost: 4,
      );
      await store.catalog.addOrUpdateProduct(product);
      final basePrice = store.catalog.productPriceFor(product.id, 'retail')!;
      await store.catalog.setProductPriceOverride(
        productPriceId: basePrice.id,
        currencyCode: 'LBP',
        amount: 1800000,
      );
      expect(store.catalog.defaultProductUsdPrice(product), 10);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-set022-editor',
          fullName: 'Financial settings editor',
          username: 'm02-w1-set022-editor',
          passwordHash: '',
          roleId: 'm02-w1-set022-editor-role',
        ),
        currentRole: 'Financial settings editor',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedSettingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final pricingCard = find.ancestor(
        of: find.text(tr.text('currencies_pricing_desc')),
        matching: find.byType(Card),
      );
      expect(pricingCard, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: pricingCard,
          matching: find.widgetWithText(FilledButton, tr.text('edit')),
        ),
      );
      await tester.pumpAndSettle();
      final invoiceCurrency = find.byWidgetPredicate(
        (widget) => widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText ==
                tr.text('default_sale_invoice_currency'),
      );
      await tester.ensureVisible(invoiceCurrency);
      await tester.tap(invoiceCurrency);
      await tester.pumpAndSettle();
      await tester.tap(find.text('LBP').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(store.runtime.profile.defaultSaleInvoiceCurrency, 'LBP');
      expect(store.catalog.defaultProductUsdPrice(product), 20);
      final db = SqliteMigrationManager.database!;
      final profileRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(profileRow.read<String>('value')) as Map<String, dynamic>;
      expect(persistedProfile['defaultSaleInvoiceCurrency'], 'LBP');
      final priceRow = await db.customSelect(
        '''SELECT currency_code, amount FROM product_price_overrides
           WHERE product_price_id = ? AND currency_code = 'LBP' ''',
        variables: <Variable<Object>>[Variable<String>(basePrice.id)],
      ).getSingle();
      expect(priceRow.read<String>('currency_code'), 'LBP');
      expect(priceRow.read<double>('amount'), 1800000);
    },
  );
}
