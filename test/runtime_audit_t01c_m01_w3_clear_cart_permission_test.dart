import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL004-PERMISSIONS
  testWidgets('clear cart control requires salesCreate permission',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w3-sal004-permission-product',
        code: 'W3-SAL004-PERMISSION',
        name: 'Clear cart permission probe',
        stock: 5,
        price: 13,
        cost: 4,
      ),
    );
    final actor = store.security.activeUser!;
    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 cashier',
      permissions: <String>{AppPermission.salesView, AppPermission.salesCreate},
      rememberLogin: false,
    );

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.text('Clear cart permission probe').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    var clearButton = find.ancestor(
      of: find.text(tr.text('clear_cart')),
      matching: find.byType(TextButton),
    );
    expect(clearButton, findsOneWidget);
    expect(tester.widget<TextButton>(clearButton).onPressed, isNotNull);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 sales viewer',
      permissions: <String>{AppPermission.salesView},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    clearButton = find.ancestor(
      of: find.text(tr.text('clear_cart')),
      matching: find.byType(TextButton),
    );
    expect(clearButton, findsOneWidget);
    expect(tester.widget<TextButton>(clearButton).onPressed, isNull);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 cashier restored',
      permissions: <String>{AppPermission.salesView, AppPermission.salesCreate},
      rememberLogin: false,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    clearButton = find.ancestor(
      of: find.text(tr.text('clear_cart')),
      matching: find.byType(TextButton),
    );
    expect(tester.widget<TextButton>(clearButton).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
