import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-PUR015-PERMISSIONS
  testWidgets('purchase draft line is denied to viewers and available to managers',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w3-pur015-permission-product',
        code: 'M01-W3-PUR015-PERMISSION',
        name: 'Purchase permission line probe',
        stock: 0,
        price: 12,
        cost: 6,
      ),
    );
    final actor = store.security.activeUser!;

    Future<void> mountWorkstation() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: PurchaseWorkstationPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 purchase viewer',
      permissions: <String>{AppPermission.purchasesView},
      rememberLogin: false,
    );
    await mountWorkstation();
    final tr = AppLocalizations.of(
        tester.element(find.byType(PurchaseWorkstationPage)));
    expect(find.text(tr.text('no_access_purchase_records')), findsOneWidget);
    expect(find.text('Purchase permission line probe'), findsNothing);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 purchase manager',
      permissions: <String>{
        AppPermission.purchasesView,
        AppPermission.purchasesManage,
      },
      rememberLogin: false,
    );
    await mountWorkstation();
    await tester.tap(find.text('Purchase permission line probe').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final dialogTr = AppLocalizations.of(tester.element(find.byType(AlertDialog)));
    final quantity = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == dialogTr.text('quantity'),
    );
    final cost = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == dialogTr.text('cost'),
    );
    expect(quantity, findsOneWidget);
    expect(cost, findsOneWidget);
    await tester.enterText(quantity, '2');
    await tester.enterText(cost, '6');
    await tester.tap(find.text(dialogTr.text('add_to_cart')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('Purchase permission line probe'), findsOneWidget);
    expect(find.textContaining('2 '), findsOneWidget);
    expect(find.text(tr.text('shortcut_cart_empty')), findsNothing);
    final durablePurchases =
        await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS row_count FROM purchases',
    ).getSingle();
    expect(durablePurchases.read<int>('row_count'), 0);
    expect(tester.takeException(), isNull);
  });
}
