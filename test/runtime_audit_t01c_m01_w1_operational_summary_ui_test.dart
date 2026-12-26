import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/reports/reports_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/widgets/report_card.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'RPT-017.normal reports page renders seeded operational totals and product row',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await cashFixture.seedOpenCashDrawerForStore(store);
      const productId = 'm01-w1-rpt017-ui-product';
      const productName = 'M01 W1 Operational Report Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-RPT017-UI',
          name: productName,
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-rpt017-supplier',
        supplierName: 'M01 W1 Operational Report Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: productName,
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-rpt017-customer',
        customerName: 'M01 W1 Operational Report Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: productName,
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      await store.commerce.settleSalePayment(
        saleId: sale.id,
        amount: 20,
        paymentMethod: 'Cash',
        idempotencyKey: 'm01-w1-rpt017-sale-cash',
      );
      final expense = Expense(
        id: 'm01-w1-rpt017-expense',
        title: 'M01 W1 Operational Report Expense',
        category: 'General',
        amount: 3,
        date: DateTime.now(),
        notes: 'Operational report fixture',
      );
      await store.commerce.addOrUpdateExpense(expense);
      await store.commerce.postExpense(expense.id);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: ReportsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
      String money(double value) =>
          formatUsdReferenceAmount(value, store.runtime.profile);
      Finder reportCard(String title) => find.ancestor(
            of: find.text(title),
            matching: find.byType(ReportCard),
          );

      final dailySalesCard = reportCard(tr.text('daily_sales_report'));
      expect(dailySalesCard, findsOneWidget);
      expect(
        find.descendant(
          of: dailySalesCard,
          matching: find.textContaining(money(20)),
        ),
        findsOneWidget,
      );
      final purchasesCard = reportCard(tr.text('monthly_purchases'));
      expect(purchasesCard, findsOneWidget);
      expect(
        find.descendant(
          of: purchasesCard,
          matching: find.text(money(20)),
        ),
        findsOneWidget,
      );
      final expensesCard = reportCard(tr.text('expenses_report'));
      expect(expensesCard, findsOneWidget);
      expect(
        find.descendant(
          of: expensesCard,
          matching: find.textContaining(money(3)),
        ),
        findsOneWidget,
      );
      final cashCard = reportCard(tr.text('today_cash_movement'));
      expect(cashCard, findsOneWidget);
      expect(
        find.descendant(
          of: cashCard,
          matching: find.text(
            '${tr.text('cash_in')}: ${money(20)} • ${tr.text('cash_out')}: ${money(3)}',
          ),
        ),
        findsOneWidget,
      );
      final topProductsSection = find.ancestor(
        of: find.text(tr.text('top_selling_products')),
        matching: find.byType(Card),
      );
      expect(topProductsSection, findsOneWidget);
      expect(
        find.descendant(
          of: topProductsSection,
          matching: find.text(productName),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: topProductsSection,
          matching: find.text('2.0 ${tr.text('units')}'),
        ),
        findsOneWidget,
      );
    },
  );
}
