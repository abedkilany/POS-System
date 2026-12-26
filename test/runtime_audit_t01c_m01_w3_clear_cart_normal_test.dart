import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL004-NORMAL
  testWidgets('confirmed clear cart removes transient items without a sale',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w3-sal004-clear-product',
        code: 'W3-SAL004-CLEAR',
        name: 'Clear cart probe',
        stock: 5,
        price: 13,
        cost: 4,
      ),
    );
    await store.security.applySessionUser(
      activeUser: store.security.activeUser!,
      currentRole: 'M01 W3 cashier',
      permissions: <String>{AppPermission.salesCreate},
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

    await tester.tap(find.text('Clear cart probe').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('${tr.text('items')}: 1'), findsOneWidget);

    await tester.tap(find.text(tr.text('clear_cart')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('confirm_clear_cart')), findsOneWidget);
    await tester.tap(find.text(tr.text('clear')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM sales',
    ).getSingle();
    expect(rows.read<int>('n'), 0);
    expect(tester.takeException(), isNull);
  });
}
