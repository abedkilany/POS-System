import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting reader can open the inventory count variance report',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-rpt016-permission-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-RPT016-PERM',
          name: 'M01 W3 permission report product',
          stock: 0,
          cost: 7,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M01 W3 permission report warehouse',
        code: 'M01-W3-RPT016-WH',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'M01 W3 report permission fixture',
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'M01 W3 report permission fixture',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: productId,
        countedQty: 6,
      );
      await store.inventory.approveInventoryCount(session.id);

      const grants = <String>{AppPermission.accountingView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-rpt016-reader',
          fullName: 'M01 W3 inventory report reader',
          username: 'm01-w3-rpt016-reader',
          roleId: 'm01-w3-rpt016-reader-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W3 inventory report reader',
        permissions: grants,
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
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(store.security.canViewAccounting, isTrue);
      await tester.tap(find.text('Financial reports').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text(tr.text('inventory')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('Inventory count variances'), findsOneWidget);
      await tester.tap(find.text('Inventory count variances'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W3 permission report product'), findsOneWidget);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w3-rpt016-no-reader',
          fullName: 'M01 W3 restricted report user',
          username: 'm01-w3-rpt016-no-reader',
          roleId: 'm01-w3-rpt016-no-reader-role',
          passwordHash: '',
          extraPermissions: <String>{},
        ),
        currentRole: 'M01 W3 restricted report user',
        permissions: <String>{},
        rememberLogin: false,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text('Inventory count variances'), findsNothing);
    },
  );
}
