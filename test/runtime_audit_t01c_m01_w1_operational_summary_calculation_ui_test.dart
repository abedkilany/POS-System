import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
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
    'RPT-017.calculation displays totals derived from the exact seeded rows',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      await cashFixture.seedOpenCashDrawerForStore(store);
      const productId = 'm01-w1-rpt017-calc-product';
      const productName = 'M01 W1 Report Calculation Product';
      const supplierId = 'm01-w1-rpt017-calc-supplier';
      const customerId = 'm01-w1-rpt017-calc-customer';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-RPT017-CALC',
          name: productName,
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'M01 W1 Report Calculation Supplier',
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
        customerId: customerId,
        customerName: 'M01 W1 Report Calculation Customer',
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
        idempotencyKey: 'm01-w1-rpt017-calc-sale-cash',
      );
      final expense = Expense(
        id: 'm01-w1-rpt017-calc-expense',
        title: 'M01 W1 Report Calculation Expense',
        category: 'General',
        amount: 3,
        date: DateTime.now(),
        notes: 'Calculation fixture',
      );
      await store.commerce.addOrUpdateExpense(expense);
      await store.commerce.postExpense(expense.id);

      // Compute expected totals from the durable fixture rows, rather than
      // repeating the setup literals as the report expectation.
      final saleRows = await database.customSelect(
        '''SELECT si.quantity, si.unit_price, s.discount
           FROM sales s JOIN sale_items si ON si.sale_id = s.id
           WHERE s.id = ? AND s.deleted_at = ''
             AND lower(s.status) NOT IN ('cancelled', 'returned')''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      final purchaseRows = await database.customSelect(
        '''SELECT pi.quantity, pi.unit_cost
           FROM purchases p JOIN purchase_items pi ON pi.purchase_id = p.id
           WHERE p.id = ? AND p.deleted_at = ''
             AND lower(p.status) NOT IN ('cancelled', 'returned')''',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      final expenseRows = await database.customSelect(
        '''SELECT amount FROM expenses
           WHERE id = ? AND deleted_at = '' AND lower(expense_status) = 'posted' ''',
        variables: <Variable<Object>>[Variable<String>(expense.id)],
      ).get();
      final cashRows = await database.customSelect(
        '''SELECT direction, amount FROM cash_ledger_transactions
           WHERE deleted_at = '' AND reference_id IN (?, ?)''',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>(expense.id),
        ],
      ).get();
      expect(saleRows, hasLength(1));
      expect(purchaseRows, hasLength(1));
      expect(expenseRows, hasLength(1));
      expect(cashRows, hasLength(2));
      final expectedSales = saleRows.fold<double>(0, (sum, row) {
        final line = row.read<double>('quantity') *
            row.read<double>('unit_price');
        return sum +
            (line - row.read<double>('discount'))
                .clamp(0, double.infinity)
                .toDouble();
      });
      final expectedPurchases = purchaseRows.fold<double>(
        0,
        (sum, row) => sum +
            row.read<double>('quantity') * row.read<double>('unit_cost'),
      );
      final expectedExpenses = expenseRows.fold<double>(
        0,
        (sum, row) => sum + row.read<double>('amount'),
      );
      final expectedCashIn = cashRows
          .where((row) => row.read<String>('direction') == 'in')
          .fold<double>(0, (sum, row) => sum + row.read<double>('amount'));
      final expectedCashOut = cashRows
          .where((row) => row.read<String>('direction') == 'out')
          .fold<double>(0, (sum, row) => sum + row.read<double>('amount'));
      expect(expectedSales, 20);
      expect(expectedPurchases, 20);
      expect(expectedExpenses, 3);
      expect(expectedCashIn, 20);
      expect(expectedCashOut, 3);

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

      final salesCard = reportCard(tr.text('daily_sales_report'));
      expect(salesCard, findsOneWidget);
      expect(
        find.descendant(
          of: salesCard,
          matching: find.textContaining(money(expectedSales)),
        ),
        findsOneWidget,
      );
      final cashCard = reportCard(tr.text('today_cash_movement'));
      expect(cashCard, findsOneWidget);
      expect(
        find.descendant(
          of: cashCard,
          matching: find.text(
            '${tr.text('cash_in')}: ${money(expectedCashIn)} • '
            '${tr.text('cash_out')}: ${money(expectedCashOut)}',
          ),
        ),
        findsOneWidget,
      );
      final purchasesCard = reportCard(tr.text('monthly_purchases'));
      expect(purchasesCard, findsOneWidget);
      expect(
        find.descendant(
          of: purchasesCard,
          matching: find.text(money(expectedPurchases)),
        ),
        findsOneWidget,
      );
      final expensesCard = reportCard(tr.text('expenses_report'));
      expect(expensesCard, findsOneWidget);
      expect(
        find.descendant(
          of: expensesCard,
          matching: find.textContaining(money(expectedExpenses)),
        ),
        findsOneWidget,
      );
    },
  );
}
