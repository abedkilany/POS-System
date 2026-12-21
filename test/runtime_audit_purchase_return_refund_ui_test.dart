import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'app_store_workflow_test.dart' as cashFixture;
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

Future<(AppStore, String, String)> _seedRefundablePurchaseReturn() async {
  final store = await support.readyPhase5SqliteStore();
  final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
  const productId = 'audit-purchase-refund-ui-product';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: productId,
    code: 'AUD-PUR-REFUND-UI',
    name: 'Purchase return UI probe',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  final purchase = await store.commerce.createPurchase(
    supplierId: 'audit-purchase-refund-ui-supplier',
    supplierName: 'Purchase return UI supplier',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'Purchase return UI probe',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final authorized = await store.security.authorizeSensitiveAction(
    action: SensitiveAction.purchaseReverse,
    password: 'OwnerPass123',
  );
  expect(authorized, isTrue);
  final returned = await store.commerce.createPurchaseReturn(
    sourcePurchaseId: purchase.id,
    items: <PurchaseItem>[
      PurchaseItem(
        sourceLineId: purchase.items.single.lineId,
        productId: productId,
        productName: 'Purchase return UI probe',
        quantity: 10,
        unitCost: 4,
      ),
    ],
    reason: 'Disposable purchase return UI fixture',
  );
  return (store, returned.id, drawerId);
}

Future<double> _drawerBalance(String drawerId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(drawerId)],
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'cash page posts a partial supplier refund for a purchase return (R06)',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final (store, returnId, drawerId) =
          await _seedRefundablePurchaseReturn();
      expect(
        await store.commerce.refundablePurchaseReturnCashAmount(returnId),
        closeTo(40, 0.0001),
      );
      expect(await _drawerBalance(drawerId), closeTo(1000, 0.0001));

      await tester.pumpWidget(_wrap(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Purchase return refund'),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final dialog = find.byType(AlertDialog);
      final amountField = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      expect(amountField, findsNWidgets(2));
      await tester.enterText(amountField.first, '15.00');
      await tester.tap(find.widgetWithText(FilledButton, 'Post refund'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(
        await store.commerce.refundablePurchaseReturnCashAmount(returnId),
        closeTo(25, 0.0001),
      );
      expect(await _drawerBalance(drawerId), closeTo(1015, 0.0001));
      final refunds = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT amount FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND direction = 'in'
          AND reference_type = 'purchase_return_refund'
          AND reference_id LIKE ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>('$returnId:%')],
      ).get();
      expect(refunds, hasLength(1));
      expect((refunds.single.data['amount'] as num).toDouble(),
          closeTo(15, 0.0001));
      expect(tester.takeException(), isNull);
    },
  );
}
