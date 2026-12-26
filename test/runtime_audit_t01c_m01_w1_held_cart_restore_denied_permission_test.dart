import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-003.permissions restricted actor cannot consume a persisted held cart',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal003-held-product',
          code: 'M01-W1-SAL003-HELD',
          name: 'M01 W1 Held Cart Product',
          stock: 5,
          price: 14,
          cost: 6,
        ),
      );
      const heldStorageKey = 'sale_held_carts_v1';
      const persistedCart =
          '[{"id":"m01-w1-sal003-held","name":"Protected held cart",'
          '"createdAt":"2026-12-25T12:00:00.000", "items":[{'
          '"productId":"m01-w1-sal003-held-product",'
          '"productName":"M01 W1 Held Cart Product","quantity":2,'
          '"saleUnitId":"unit","saleUnit":{"id":"unit",'
          '"name":"unit","conversionToBase":1,"price":14,'
          '"originalPrice":14,"originalCurrency":"USD",'
          '"barcode":"","isDefault":true}}]}]';
      await LocalDatabaseService.setString(heldStorageKey, persistedCart);

      const permissions = <String>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-sal003-viewer',
          fullName: 'M01 W1 Sales Viewer',
          username: 'm01-w1-sal003-viewer',
          passwordHash: '',
          roleId: 'm01-w1-sal003-viewer-role',
          extraPermissions: permissions,
        ),
        currentRole: 'M01 W1 Sales Viewer',
        permissions: permissions,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.canSell, isFalse);

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final restore = find.widgetWithText(
        TextButton,
        '${tr.text('restore')} (1)',
      );
      expect(restore, findsOneWidget);
      expect(tester.widget<TextButton>(restore).onPressed, isNull);
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(LocalDatabaseService.getString(heldStorageKey), persistedCart);

      await tester.tap(restore);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(find.text('Protected held cart'), findsNothing);
      expect(LocalDatabaseService.getString(heldStorageKey), persistedCart);
      expect(tester.takeException(), isNull);
    },
  );
}
