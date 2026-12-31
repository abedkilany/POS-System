import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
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
    'SAL-015.permissions view-only actor cannot add a quick product',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productName = 'M01 W1 Restricted Cart Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal015-permission-product',
          code: 'M01-W1-SAL015-PERMISSION',
          name: productName,
          stock: 5,
          price: 10,
          cost: 4,
        ),
      );
      const permissions = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-sal015-viewer',
          fullName: 'M01 W1 Sales Viewer',
          username: 'm01-w1-sal015-viewer',
          passwordHash: '',
          roleId: 'm01-w1-sal015-viewer-role',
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
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(find.text(tr.text('role_not_allowed_to_sell')), findsOneWidget);
      expect(store.commerce.sales, isEmpty);
    },
  );
}
