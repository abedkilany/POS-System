import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounts/account_ledger_widgets.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('customer payment dialog caps two invoice allocations in voucher currency',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final (store, dollarSale, poundSale) = (await tester.runAsync(() async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(
        currency: 'USD',
        baseCurrency: 'USD',
        currencies: const [
          FinancialCurrency(code: 'USD', name: 'US Dollar', symbol: r'$',
              decimalPlaces: 2, cashDecimalPlaces: 2),
          FinancialCurrency(code: 'LBP', name: 'Lebanese Pound', symbol: 'LBP',
              decimalPlaces: 0, cashDecimalPlaces: 0),
        ],
        exchangeRates: [
          CurrencyExchangeRate(
            id: 't01c-allocation-usd-lbp',
            fromCurrency: 'USD',
            toCurrency: 'LBP',
            rate: 90000,
            effectiveAt: DateTime.utc(2020),
            source: 'audit fixture',
          ),
        ],
        usdToLbpRate: 90000,
      ));
      await store.commerce.addOrUpdateCustomer(Customer(
        id: 't01c-invoice-payer',
        name: 'Invoice allocation customer',
        phone: '',
        address: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 't01c-allocation-product',
        code: 'T01C-ALLOC',
        name: 'Allocation fixture item',
        stock: 0,
        price: 10,
        cost: 4,
      ).copyWith(trackStock: false));

      final dollarSale = await store.commerce.createSale(
        customerId: 't01c-invoice-payer',
        customerName: 'Invoice allocation customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'USD',
        paymentCurrency: 'USD',
        items: const [
          SaleItem(productId: 't01c-allocation-product',
              productName: 'Allocation fixture item', quantity: 1, unitPrice: 10),
        ],
      );
      final poundSale = await store.commerce.createSale(
        customerId: 't01c-invoice-payer',
        customerName: 'Invoice allocation customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'USD',
        items: const [
          SaleItem(productId: 't01c-allocation-product',
              productName: 'Allocation fixture item', quantity: 1, unitPrice: 10),
        ],
      );
      return (store, dollarSale, poundSale);
    }))!;
    expect(dollarSale.balanceDue, 10);
    expect(poundSale.balanceDue, 900000);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => showAccountPaymentDialog(
              context: context,
              store: store,
              accountType: 'customer',
              accountId: 't01c-invoice-payer',
              accountName: 'Invoice allocation customer',
            ),
            child: const Text('Open account payment'),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open account payment'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final tr = AppLocalizations.of(tester.element(dialog));
    await tester.tap(find.widgetWithText(TextButton, tr.text('select_all')));
    await tester.pumpAndSettle();
    final amount = find.byWidgetPredicate(
      (widget) => widget is TextFormField &&
          widget.controller?.text == '20.00',
    );
    expect(amount, findsOneWidget);
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '21');
    final save = find.descendant(
      of: dialog,
      matching: find.widgetWithText(FilledButton, tr.text('save')),
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('payment_exceeds_selected_invoices')), findsOneWidget);
    final db = SqliteMigrationManager.database!;
    const customerReceipts =
        "SELECT id FROM receipt_vouchers WHERE customer_id = 't01c-invoice-payer'";
    expect(await tester.runAsync(() => db.customSelect(customerReceipts).get()),
        isEmpty);

    final amountField = find.byWidgetPredicate(
      (widget) => widget is TextFormField &&
          widget.controller?.text == '21',
    );
    await tester.ensureVisible(amountField);
    await tester.enterText(amountField, '16');
    final paymentMethod = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(paymentMethod);
    await tester.tap(paymentMethod);
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('payment_card')).last);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(save);
      final deadline = Stopwatch()..start();
      while (deadline.elapsed < const Duration(seconds: 5)) {
        final receipt = await db.customSelect(customerReceipts).getSingleOrNull();
        if (receipt != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      throw StateError('The dialog did not persist the allocated receipt.');
    });
    await tester.pumpAndSettle();

    final receipt = await db.customSelect(
      "SELECT id, amount, unallocated_amount, currency, payment_method "
      "FROM receipt_vouchers WHERE customer_id = 't01c-invoice-payer'",
    ).getSingle();
    final receiptId = receipt.read<String>('id');
    expect(receipt.read<double>('amount'), 16);
    expect(receipt.read<double>('unallocated_amount'), 0);
    expect(receipt.read<String>('currency'), 'USD');
    expect(receipt.read<String>('payment_method'), 'Card');

    final allocations = await db.customSelect(
      '''
      SELECT reference_id, amount, reference_amount, reference_currency, exchange_rate
      FROM payment_allocations WHERE voucher_id = ? AND status = 'active'
      ''',
      variables: [Variable<String>(receiptId)],
    ).get();
    expect(allocations.map((allocation) => (
      allocation.read<String>('reference_id'),
      allocation.read<double>('amount'),
      allocation.read<double>('reference_amount'),
      allocation.read<String>('reference_currency'),
      allocation.read<double>('exchange_rate'),
    )), unorderedEquals([
      (dollarSale.id, 10.0, 10.0, 'USD', 1.0),
      (poundSale.id, 6.0, 540000.0, 'LBP', 90000.0),
    ]));

    final sales = await db.customSelect(
      'SELECT id, paid_amount, payment_status FROM sales WHERE id IN (?, ?)',
      variables: [Variable<String>(dollarSale.id), Variable<String>(poundSale.id)],
    ).get();
    expect(sales.map((sale) => (
      sale.read<String>('id'),
      sale.read<double>('paid_amount'),
      sale.read<String>('payment_status'),
    )), unorderedEquals([
      (dollarSale.id, 10.0, 'paid'),
      (poundSale.id, 540000.0, 'partial'),
    ]));

    final journal = await db.customSelect(
      '''
      SELECT je.id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = ?
        AND je.status = 'posted' AND je.deleted_at = ''
      GROUP BY je.id
      ''',
      variables: [Variable<String>(receiptId)],
    ).getSingle();
    expect(journal.read<double>('debit'), 16);
    expect(journal.read<double>('credit'), 16);

    await tester.runAsync(() async {
      final reversed = await CashReversalService(db).reverseReference(
        referenceType: 'receipt_voucher',
        referenceId: receiptId,
        reason: 'Audit allocation reversal',
      );
      expect(reversed, 1);

      final original = await db.customSelect(
        "SELECT status FROM receipt_vouchers WHERE id = ? AND deleted_at = ''",
        variables: [Variable<String>(receiptId)],
      ).getSingle();
      expect(original.read<String>('status'), 'reversed');
      final reversedAllocations = await db.customSelect(
        "SELECT reference_id, reference_amount, status FROM payment_allocations "
        "WHERE voucher_id = ? AND deleted_at = ''",
        variables: [Variable<String>(receiptId)],
      ).get();
      expect(reversedAllocations.map((allocation) => (
        allocation.read<String>('reference_id'),
        allocation.read<double>('reference_amount'),
        allocation.read<String>('status'),
      )), unorderedEquals([
        (dollarSale.id, 10.0, 'reversed'),
        (poundSale.id, 540000.0, 'reversed'),
      ]));

      final sales = await db.customSelect(
        'SELECT paid_amount, payment_status FROM sales WHERE id IN (?, ?)',
        variables: [Variable<String>(dollarSale.id), Variable<String>(poundSale.id)],
      ).get();
      expect(sales, hasLength(2));
      for (final sale in sales) {
        expect(sale.read<double>('paid_amount'), 0);
        expect(sale.read<String>('payment_status'), 'unpaid');
      }

      final compensation = await db.customSelect(
        '''
        SELECT SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
        FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reversed_entry_id = ? AND je.deleted_at = ''
        GROUP BY je.id
        ''',
        variables: [Variable<String>(journal.read<String>('id'))],
      ).getSingle();
      expect(compensation.read<double>('debit'), 16);
      expect(compensation.read<double>('credit'), 16);
    });
  });
}
