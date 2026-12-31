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
import 'package:ventio/models/sale_item.dart';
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
    'AUD-T01C-M02-W1-SET-007-X-01 Settings exchange rate drives durable sale amount',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm02-w1-set007-fx-sale-item',
          code: 'M02-W1-SET007-FX',
          name: 'SET-007 exchange-rate item',
          stock: 1,
          price: 10,
          cost: 4,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-set007-editor',
          fullName: 'SET-007 settings editor',
          username: 'm02-w1-set007-editor',
          passwordHash: '',
          roleId: 'm02-w1-set007-editor-role',
        ),
        currentRole: 'SET-007 settings editor',
        permissions: const <String>{
          AppPermission.settingsManage,
          AppPermission.salesCreate,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedSettingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_currency_pricing')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('add_exchange_rate')));
      await tester.pumpAndSettle();
      final rateField = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('exchange_rate'),
      );
      expect(rateField, findsOneWidget);
      await tester.enterText(rateField, '90000');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final configuredRate = store.runtime.profile.exchangeRates.singleWhere(
        (rate) => rate.fromCurrency == 'USD' && rate.toCurrency == 'LBP',
      );
      expect(configuredRate.rate, 90000);
      final sale = await store.commerce.createSale(
        customerName: 'SET-007 rate consumer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'LBP',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm02-w1-set007-fx-sale-item',
            productName: 'SET-007 exchange-rate item',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      expect(sale.invoiceCurrency, 'LBP');
      expect(sale.total, 900000);
      expect(sale.baseCurrency, 'USD');
      expect(sale.baseAmount, 10);

      final db = SqliteMigrationManager.database!;
      final durableProfile = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final profileJson =
          jsonDecode(durableProfile.read<String>('value'))
              as Map<String, dynamic>;
      final rates = profileJson['exchangeRates'] as List<dynamic>;
      expect(
        rates.cast<Map<String, dynamic>>().any(
              (rate) => rate['fromCurrency'] == 'USD' &&
                  rate['toCurrency'] == 'LBP' && rate['rate'] == 90000,
            ),
        isTrue,
      );
      final persistedSale = await db.customSelect(
        '''SELECT invoice_currency, transaction_amount, base_currency,
                  base_amount, exchange_rate_at_invoice
           FROM sales WHERE id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(persistedSale.read<String>('invoice_currency'), 'LBP');
      expect(persistedSale.read<double>('transaction_amount'), 900000);
      expect(persistedSale.read<String>('base_currency'), 'USD');
      expect(persistedSale.read<double>('base_amount'), 10);
      expect(persistedSale.read<double>('exchange_rate_at_invoice'), 90000);
    },
  );
}
