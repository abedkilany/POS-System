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
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-017.permissions sales-create actor can remove a draft cart line',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cart-granted-product',
          code: 'M01-W1-CART-GRANTED',
          name: 'M01 W1 Cart Granted Product',
          stock: 5,
          price: 23,
          cost: 8,
        ),
      );
      const actorId = 'm01-w1-cart-sales-create-actor';
      const grants = <AppPermission>{
        AppPermission.salesView,
        AppPermission.salesCreate,
      };
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W1 Sales Create Actor',
          username: actorId,
          passwordHash: '',
          roleId: 'm01-w1-cart-sales-create-role',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W1 Sales Create Actor',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.canSell, isTrue);

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text('M01 W1 Cart Granted Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final delete = find.byTooltip(tr.text('delete'));
      expect(delete, findsOneWidget);
      expect(tester.widget<IconButton>(delete).onPressed, isNotNull);

      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('invoice_empty')), findsOneWidget);
      expect(find.byTooltip(tr.text('delete')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
