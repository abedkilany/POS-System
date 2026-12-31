import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: AccountingPage(store: store),
    );

Future<void> _setAccountingActor(AppStore store, {required bool allowed}) async {
  final permissions = allowed
      ? <String>{AppPermission.accountingView}
      : <String>{AppPermission.customersView};
  final id = allowed ? 'm01-w3-sup005-accountant' : 'm01-w3-sup005-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: id,
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP005-PERMISSIONS
  // AUD-T01C-M01-W3-SUP005-CALCULATION
  testWidgets(
    'AUD-T01C-M01-W3-SUP005: accounting permission gates supplier subledger and the rendered supplier balance matches a credit purchase',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(Supplier(
          id: 'm01-w3-sup005-supplier',
          name: 'W3 Supplier Ledger',
          phone: '555-0505',
          address: 'W3 Supplier Road',
          notes: '',
        ));
        await ready.catalog.addOrUpdateProduct(Product(
          id: 'm01-w3-sup005-product',
          code: 'W3-SUP005',
          name: 'W3 Purchase Item',
          price: 22,
          cost: 10,
          stock: 10,
          category: 'Audit',
        ));
        await ready.commerce.createPurchase(
          supplierId: 'm01-w3-sup005-supplier',
          supplierName: 'W3 Supplier Ledger',
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'm01-w3-sup005-product',
              productName: 'W3 Purchase Item',
              quantity: 2,
              unitCost: 15,
            ),
          ],
        );
        expect(
          ready.accounting
              .accountBalance('supplier', 'm01-w3-sup005-supplier')
              .abs(),
          30,
        );
        await _setAccountingActor(ready, allowed: false);
        return ready;
      }))!;

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final deniedText = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      ).text('no_access_accounting_data');
      expect(find.text(deniedText), findsOneWidget);

      await tester.runAsync(() => _setAccountingActor(store, allowed: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Suppliers').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('W3 Supplier Ledger'), findsOneWidget);
      final ledgerLabel = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      ).text('account_ledger');
      final ledgerButton = find.text(ledgerLabel).first;
      expect(ledgerButton, findsOneWidget);
      await tester.tap(ledgerButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('W3 Supplier Ledger'), findsWidgets);
      expect(
        store.accounting.accountBalance('supplier', 'm01-w3-sup005-supplier')
            .abs(),
        30,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
