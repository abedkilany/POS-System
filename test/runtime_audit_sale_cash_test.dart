import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cash_fixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<(AppStore, String, String)> _seed() async {
  final store = await support.readyPhase5SqliteStore();
  final drawer = await cash_fixture.seedOpenCashDrawerForStore(store);
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-cash-p', code: 'AUD-CASH', stock: 0, price: 10, cost: 4));
  await store.commerce.createPurchase(supplierId: 'audit-s', supplierName: 'Supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [PurchaseItem(productId: 'audit-cash-p', productName: 'Coffee',
      quantity: 10, unitCost: 4)]);
  final sale = await store.commerce.createSale(customerId: 'audit-c',
    customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [SaleItem(productId: 'audit-cash-p', productName: 'Coffee',
      quantity: 3, unitPrice: 10)]);
  return (store, sale.id, drawer);
}

Future<double> _balance(String drawer) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(drawer)]).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

Future<int> _cashCount() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM cash_ledger_transactions').getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('partial receipt retry does not duplicate cash or customer credit', () async {
    final (store, saleId, drawer) = await _seed();
    final initialCount = await _cashCount();
    Future<void> pay() async {
      await store.commerce.settleSalePayment(saleId: saleId, amount: 10,
        paymentMethod: 'Cash', idempotencyKey: 'audit-receipt-partial');
    }
    await pay();
    expect(await _balance(drawer), 1010);
    expect(await _cashCount(), initialCount + 1);
    await pay();
    expect(await _balance(drawer), 1010);
    expect(await _cashCount(), initialCount + 1);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', 'audit-c'), 20);
  });

  test('retry of final receipt remains idempotent after balance reaches zero', () async {
    final (store, saleId, drawer) = await _seed();
    final initialCount = await _cashCount();
    Future<void> pay() async {
      await store.commerce.settleSalePayment(saleId: saleId, amount: 30,
        paymentMethod: 'Cash', idempotencyKey: 'audit-receipt-full');
    }
    await pay();
    await pay();
    expect(await _balance(drawer), 1030);
    expect(await _cashCount(), initialCount + 1);
  });

  test('invoice receipt posts and reverses linked sale drawer and accounting values',
      () async {
    final (store, saleId, drawer) = await _seed();
    final db = SqliteMigrationManager.database!;
    const key = 't01c-specific-invoice-cash';
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', 'audit-c'), 30);
    expect(await _balance(drawer), 1000);

    final paid = await store.commerce.settleSalePayment(
      saleId: saleId, amount: 12, paymentMethod: 'Cash', idempotencyKey: key,
    );
    expect(paid.id, saleId);
    expect(paid.balanceDue, 18);
    expect(store.accounting.accountBalance('customer', 'audit-c'), 18);
    expect(await _balance(drawer), 1012);

    final receipt = await db.customSelect(
      'SELECT id, customer_id, amount, cash_location_id, cash_drawer_session_id '
      'FROM receipt_vouchers WHERE idempotency_key = ?',
      variables: [Variable<String>(key)],
    ).getSingle();
    final id = receipt.read<String>('id');
    final identity = [Variable<String>(id)];
    final session = 'shift-${store.runtime.identity.storeId.toLowerCase()}';
    expect(receipt.read<String>('customer_id'), 'audit-c');
    expect(receipt.read<double>('amount'), 12);
    expect(receipt.read<String>('cash_location_id'), drawer);
    expect(receipt.read<String>('cash_drawer_session_id'), session);

    Future<QueryRow> allocation() => db.customSelect(
      'SELECT reference_id, reference_amount, status FROM payment_allocations '
      "WHERE voucher_type = 'receipt' AND voucher_id = ? AND deleted_at = ''",
      variables: identity,
    ).getSingle();
    expect((await allocation()).data, {
      'reference_id': saleId, 'reference_amount': 12.0, 'status': 'active',
    });
    final cash = await db.customSelect(
      'SELECT id, direction, amount, cash_location_id, cash_drawer_session_id '
      'FROM cash_ledger_transactions '
      "WHERE reference_type = 'receipt_voucher' AND reference_id = ? "
      "AND reversal_of_id = '' AND deleted_at = ''",
      variables: identity,
    ).getSingle();
    expect(cash.read<String>('direction'), 'in');
    expect(cash.read<double>('amount'), 12);
    expect(cash.read<String>('cash_location_id'), drawer);
    expect(cash.read<String>('cash_drawer_session_id'), session);
    final journal = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'receipt_voucher' "
      "AND reference_id = ? AND status = 'posted' AND deleted_at = ''",
      variables: identity,
    ).getSingle();
    final journalId = journal.read<String>('id');
    final accounts = await AccountingService.readDefaultAccountMap();
    final cashAccount = accounts['default_cash_account_id']!;
    final receivables = accounts['default_customers_account_id']!;

    Future<List<(String, double, double)>> journalLines(String entryId) async {
      final rows = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ?',
        variables: [Variable<String>(entryId)],
      ).get();
      return rows.map((line) => (
        line.read<String>('account_id'),
        line.read<double>('debit'),
        line.read<double>('credit'),
      )).toList();
    }
    expect(await journalLines(journalId), unorderedEquals([
      (cashAccount, 12.0, 0.0), (receivables, 0.0, 12.0),
    ]));

    final reversal = CashReversalService(db);
    expect(await reversal.reverseReference(
      referenceType: 'receipt_voucher', referenceId: id,
      reason: 'Reverse specific invoice receipt',
    ), 1);
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', 'audit-c'), 30);
    expect(await _balance(drawer), 1000);

    final voucher = await db.customSelect(
      "SELECT status, amount FROM receipt_vouchers WHERE id = ? AND deleted_at = ''",
      variables: identity,
    ).getSingle();
    expect(voucher.data, {'status': 'reversed', 'amount': 12.0});
    expect((await allocation()).data, {
      'reference_id': saleId, 'reference_amount': 12.0, 'status': 'reversed',
    });
    final invoice = await db.customSelect(
      'SELECT paid_amount, payment_status FROM sales WHERE id = ?',
      variables: [Variable<String>(saleId)],
    ).getSingle();
    expect(invoice.data, {'paid_amount': 0.0, 'payment_status': 'unpaid'});
    final cashUndo = await db.customSelect(
      'SELECT direction, amount, cash_location_id, cash_drawer_session_id '
      "FROM cash_ledger_transactions WHERE reversal_of_id = ? AND deleted_at = ''",
      variables: [Variable<String>(cash.read<String>('id'))],
    ).getSingle();
    expect(cashUndo.data, {
      'direction': 'out', 'amount': 12.0,
      'cash_location_id': drawer, 'cash_drawer_session_id': session,
    });
    final journalUndo = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reversed_entry_id = ? AND deleted_at = ''",
      variables: [Variable<String>(journalId)],
    ).getSingle();
    expect(await journalLines(journalUndo.read<String>('id')), unorderedEquals([
      (cashAccount, 0.0, 12.0), (receivables, 12.0, 0.0),
    ]));
  });

  test('cancel does not refund cash until an explicit refund is requested', () async {
    final (store, saleId, drawer) = await _seed();
    await store.commerce.settleSalePayment(saleId: saleId, amount: 30,
      paymentMethod: 'Cash', idempotencyKey: 'audit-receipt');
    await store.commerce.cancelSale(saleId);
    expect(await _balance(drawer), 1030);
    final refunded = await store.commerce.refundSaleCash(saleId: saleId,
      amount: 30, idempotencyKey: 'audit-refund');
    expect(refunded, 30);
    expect(await _balance(drawer), 1000);
    final before = await _cashCount();
    await store.commerce.refundSaleCash(saleId: saleId, amount: 30,
      idempotencyKey: 'audit-refund');
    expect(await _cashCount(), before);
    expect(await _balance(drawer), 1000);
  });
}
