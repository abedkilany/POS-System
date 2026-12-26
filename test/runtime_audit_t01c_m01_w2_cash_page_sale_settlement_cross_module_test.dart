import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL009-CROSS-MODULE CashPage receipt updates invoice, allocation, drawer, and journal',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final drawerId = await cashFixture.seedOpenCashDrawerForStore(store);
      const productId = 'm01-w2-cash-page-settlement-product';
      const customerId = 'm01-w2-cash-page-settlement-customer';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-CASH-PAGE-SETTLEMENT',
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-cash-page-settlement-supplier',
        supplierName: 'M01 W2 cash page settlement supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 cash page settlement product',
            quantity: 4,
            unitCost: 4,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W2 cash page settlement customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 cash page settlement product',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );
      expect(sale.balanceDue, 30);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: CashPage(store: store)),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(CashPage)));
      final receiptAction = find.text('Receipt');
      expect(receiptAction, findsOneWidget);
      await tester.ensureVisible(receiptAction);
      await tester.tap(receiptAction);
      await tester.pumpAndSettle();
      final amountField = find.byKey(const ValueKey('CashReceiptAmountField'));
      expect(amountField, findsOneWidget);
      await tester.enterText(amountField, '12.00');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('post')));
      await tester.pumpAndSettle();

      expect(store.commerce.sales.singleWhere((item) => item.id == sale.id).balanceDue, 18);
      final db = SqliteMigrationManager.database!;
      final receipt = await db.customSelect(
        "SELECT id, amount, cash_location_id FROM receipt_vouchers WHERE customer_id = ? AND amount = 12 AND deleted_at = '' ORDER BY created_at DESC LIMIT 1",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).getSingle();
      final receiptId = receipt.read<String>('id');
      expect(receipt.read<double>('amount'), 12);
      expect(receipt.read<String>('cash_location_id'), drawerId);
      final allocation = await db.customSelect(
        "SELECT reference_id, reference_amount, status FROM payment_allocations WHERE voucher_type = 'receipt' AND voucher_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(receiptId)],
      ).getSingle();
      expect(allocation.read<String>('reference_id'), sale.id);
      expect(allocation.read<double>('reference_amount'), 12);
      expect(allocation.read<String>('status'), 'active');
      final cash = await db.customSelect(
        "SELECT direction, amount, cash_location_id FROM cash_ledger_transactions WHERE reference_type = 'receipt_voucher' AND reference_id = ? AND reversal_of_id = '' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(receiptId)],
      ).getSingle();
      expect(cash.read<String>('direction'), 'in');
      expect(cash.read<double>('amount'), 12);
      expect(cash.read<String>('cash_location_id'), drawerId);
      final journal = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'receipt_voucher' AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(receiptId)],
      ).getSingle();
      final lines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[Variable<String>(journal.read<String>('id'))],
      ).get();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final receivablesAccount =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final debit = lines.singleWhere(
        (line) => line.read<String>('account_id') == cashAccount,
      );
      final credit = lines.singleWhere(
        (line) => line.read<String>('account_id') == receivablesAccount,
      );
      expect(debit.read<double>('debit'), closeTo(12, 0.0001));
      expect(debit.read<double>('credit'), 0);
      expect(credit.read<double>('debit'), 0);
      expect(credit.read<double>('credit'), closeTo(12, 0.0001));
    },
  );
}
