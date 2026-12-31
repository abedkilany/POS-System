import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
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
    'AUD-T01C-M02-W1-SET-005-X-01 branding editor footer is frozen into posted sale snapshot',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-set005-editor',
          fullName: 'Branding editor',
          username: 'm02-w1-set005-editor',
          passwordHash: '',
          roleId: 'm02-w1-set005-editor-role',
        ),
        currentRole: 'Branding editor',
        permissions: const <String>{
          AppPermission.settingsManage,
          AppPermission.salesCreate,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedSettingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final brandingCard = find.ancestor(
        of: find.text(tr.text('organization_branding_desc')),
        matching: find.byType(Card),
      );
      expect(brandingCard, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: brandingCard,
          matching: find.widgetWithText(FilledButton, tr.text('edit')),
        ),
      );
      await tester.pumpAndSettle();
      final footer = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('invoice_footer'),
      );
      await tester.ensureVisible(footer);
      await tester.enterText(footer, 'W1 branding footer frozen at posting');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(
        store.runtime.profile.footerNote,
        'W1 branding footer frozen at posting',
      );
      final db = SqliteMigrationManager.database!;
      final settingsRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(settingsRow.read<String>('value')) as Map<String, dynamic>;
      expect(
        persistedProfile['footerNote'],
        'W1 branding footer frozen at posting',
      );

      final product = support.phase5Product(
        id: 'm02-w1-set005-product',
        code: 'M02-W1-SET005',
        name: 'SET-005 branding snapshot product',
        stock: 1,
        price: 10,
        cost: 4,
      );
      await store.catalog.addOrUpdateProduct(product);
      final sale = await store.commerce.createSale(
        customerName: 'SET-005 snapshot customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: <SaleItem>[
          SaleItem(
            productId: product.id,
            productName: product.name,
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      expect(sale.postedSnapshot, isNotNull);
      expect(
        sale.postedSnapshot!.frozenStoreProfile.footerNote,
        'W1 branding footer frozen at posting',
      );
      final durableSale = (await BusinessSqliteStore.readSales(db))
          .singleWhere((item) => item.id == sale.id);
      expect(
        durableSale?.postedSnapshot?.frozenStoreProfile.footerNote,
        'W1 branding footer frozen at posting',
      );
    },
  );
}
