import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    'SAL-017.permissions view-only actor can remove by button and arrow shortcut',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal017-remove-a',
          code: 'M01-W1-SAL017-A',
          name: 'M01 W1 Remove Guard A',
          stock: 5,
          price: 10,
          cost: 4,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal017-remove-b',
          code: 'M01-W1-SAL017-B',
          name: 'M01 W1 Remove Guard B',
          stock: 5,
          price: 11,
          cost: 4,
        ),
      );
      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(find.text('M01 W1 Remove Guard A').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Remove Guard B').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 2'), findsOneWidget);

      const permissions = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-sal017-viewer',
          fullName: 'M01 W1 Cart Viewer',
          username: 'm01-w1-sal017-viewer',
          passwordHash: '',
          roleId: 'm01-w1-sal017-viewer-role',
          extraPermissions: permissions,
        ),
        currentRole: 'M01 W1 Cart Viewer',
        permissions: permissions,
        rememberLogin: false,
      );
      expect(store.security.canSell, isFalse);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final removeButtons = find.byTooltip(tr.text('delete'));
      expect(removeButtons, findsNWidgets(2));
      expect(tester.widget<IconButton>(removeButtons.first).onPressed, isNotNull);
      await tester.tap(removeButtons.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);

      // The cart arrow action follows the two-step decrement/delete path.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(find.text(tr.text('role_not_allowed_to_sell')), findsNothing);
      expect(store.commerce.sales, isEmpty);
    },
  );
}
