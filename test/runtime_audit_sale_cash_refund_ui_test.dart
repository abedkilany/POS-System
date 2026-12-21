import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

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

Future<(AppStore, String, String)> _seedRefundableSale() async {
  final store = await support.readyPhase5SqliteStore();
  final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
  const productId = 'audit-cash-refund-ui-product';
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: productId,
    code: 'AUD-CASH-REFUND-UI',
    name: 'Refund UI probe',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'audit-cash-refund-ui-supplier',
    supplierName: 'Refund UI supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: productId,
        productName: 'Refund UI probe',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final sale = await store.commerce.createSale(
    customerId: 'audit-cash-refund-ui-customer',
    customerName: 'Refund UI customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: productId,
        productName: 'Refund UI probe',
        quantity: 3,
        unitPrice: 10,
      ),
    ],
  );
  await store.commerce.settleSalePayment(
    saleId: sale.id,
    amount: 30,
    paymentMethod: 'Cash',
    idempotencyKey: 'audit-cash-refund-ui-receipt',
  );
  await store.commerce.returnSale(
    sale.id,
    returnedQuantities: const <String, double>{productId: 1},
  );
  return (store, sale.id, drawerId);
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
    'cash page posts a partial refund against a sale return entitlement (R03)',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final (store, saleId, drawerId) = await _seedRefundableSale();
      expect(await _drawerBalance(drawerId), closeTo(1030, 0.0001));
      expect(
        await store.commerce.refundableSaleCashAmount(saleId),
        closeTo(10, 0.0001),
      );

      await tester.pumpWidget(_wrap(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(OutlinedButton, 'Refund'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final amountField = find.byKey(const ValueKey('CashRefundAmountField'));
      expect(amountField, findsOneWidget);
      await tester.enterText(amountField, '4.00');
      await tester.tap(find.byKey(const ValueKey('CashRefundConfirmButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(await store.commerce.refundableSaleCashAmount(saleId),
          closeTo(6, 0.0001));
      expect(await _drawerBalance(drawerId), closeTo(1026, 0.0001));
      final refunds = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT amount FROM cash_ledger_transactions
        WHERE type = 'refund' AND direction = 'out'
          AND reference_type = 'sale_refund' AND reference_id LIKE ?
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('$saleId:%'),
        ],
      ).get();
      expect(refunds, hasLength(1));
      expect((refunds.single.data['amount'] as num).toDouble(),
          closeTo(4, 0.0001));
      expect(tester.takeException(), isNull);
    },
  );
}
