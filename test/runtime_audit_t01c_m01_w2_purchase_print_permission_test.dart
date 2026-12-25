import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'purchase viewer without print permission has no purchase print action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-purchase-print-permission-product',
          code: 'M01-W2-PURCHASE-PRINT-PERMISSION',
          name: 'M01 W2 purchase print permission item',
          stock: 0,
          price: 20,
          cost: 12,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w2-purchase-print-permission-supplier',
        supplierName: 'M01 W2 purchase print permission supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-purchase-print-permission-product',
            productName: 'M01 W2 purchase print permission item',
            quantity: 1,
            unitCost: 12,
          ),
        ],
      );

      const actorId = 'm01-w2-purchase-viewer-no-print';
      const grants = <AppPermission>{AppPermission.purchasesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 purchase viewer',
          username: actorId,
          roleId: 'm01-w2-purchase-viewer-no-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 purchase viewer without print',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewPurchases, isTrue);
      expect(store.security.hasPermission(AppPermission.purchasesPrint), isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: PurchasesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(purchase.purchaseNo).first);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      expect(find.widgetWithText(OutlinedButton, tr.text('print_invoice')),
          findsNothing);
    },
  );
}
