import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<void> _addCartProduct(WidgetTester tester, AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'm01-sales-permissions-product',
      code: 'M01-PERM',
      name: 'M01 Permission Probe',
      stock: 8,
      price: 12,
      cost: 4,
    ),
  );
  await tester.pumpWidget(_wrap(SalesPage(store: store)));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.tap(find.text('M01 Permission Probe').first);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _applySalesViewer(AppStore store) async {
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-sales-viewer',
      fullName: 'M01 Sales Viewer',
      username: 'm01-sales-viewer',
      passwordHash: '',
      roleId: 'm01-sales-viewer-role',
    ),
    currentRole: 'M01 sales viewer',
    permissions: const <String>{AppPermission.salesView},
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-SAL003-PERMISSION sales viewer cannot restore a held cart',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await _addCartProduct(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.enterText(find.byType(TextField).last, 'Held permission probe');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await _applySalesViewer(store);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final restore = find.widgetWithText(TextButton, '${tr.text('restore')} (1)');
      expect(restore, findsOneWidget);
      expect(tester.widget<TextButton>(restore).onPressed, isNull);
      expect(find.text('Held permission probe'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-M01-SAL016-PERMISSION sales viewer cannot change cart quantity',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await _addCartProduct(tester, store);
      await _applySalesViewer(store);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final increase = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
      expect(increase, findsOneWidget);
      expect(tester.widget<IconButton>(increase).onPressed, isNull);
      expect(find.text('M01 Permission Probe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-M01-SAL017-PERMISSION sales viewer cannot remove a cart line',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await _addCartProduct(tester, store);
      await _applySalesViewer(store);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final remove = find.widgetWithIcon(IconButton, Icons.delete_outline);
      expect(remove, findsOneWidget);
      expect(tester.widget<IconButton>(remove).onPressed, isNull);
      expect(find.text('M01 Permission Probe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
