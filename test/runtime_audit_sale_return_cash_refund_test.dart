import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'app_store_workflow_test.dart' as cash_fixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<(AppStore, String, String)> _seedReturnRefundSale() async {
  final store = await support.readyPhase5SqliteStore();
  final drawer = await cash_fixture.seedOpenCashDrawerForStore(store);
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-return-cash-product',
    code: 'AUD-RETURN-CASH',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'audit-return-cash-supplier',
    supplierName: 'Audit return cash supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-return-cash-product',
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final sale = await store.commerce.createSale(
    customerId: 'audit-return-cash-customer',
    customerName: 'Audit return cash customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <SaleItem>[
      SaleItem(
        productId: 'audit-return-cash-product',
        productName: 'Coffee',
        quantity: 3,
        unitPrice: 10,
      ),
    ],
  );
  return (store, sale.id, drawer);
}

Future<double> _drawerBalance(String drawerId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(drawerId)],
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

Future<List<Map<String, Object?>>> _journalLines(
  String referenceType,
  String referenceId,
) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT jl.account_id, jl.debit, jl.credit
    FROM journal_lines jl
    INNER JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = ? AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    ORDER BY jl.line_no
    ''',
    variables: <Variable<Object>>[
      Variable<String>(referenceType),
      Variable<String>(referenceId),
    ],
  ).get();
  return rows
      .map((row) => Map<String, Object?>.from(row.data))
      .toList(growable: false);
}

double _amount(
  List<Map<String, Object?>> lines,
  String accountId,
  String side,
) =>
    lines
        .where((line) => line['account_id']?.toString() == accountId)
        .fold<double>(
          0,
          (sum, line) => sum + (line[side] as num).toDouble(),
        );

Future<Map<String, List<Map<String, Object?>>>> _refundSnapshot() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in <String>[
    'cash_locations',
    'cash_drawer_sessions',
    'cash_ledger_transactions',
    'journal_entries',
    'journal_lines',
    'account_transactions',
    'sales',
    'receipt_vouchers',
    'payment_allocations',
    'cash_refund_allocations',
  ]) {
    final rows = (await db.customSelect('SELECT * FROM $table').get())
        .map((row) => Map<String, Object?>.from(row.data))
        .toList();
    rows.sort((left, right) => jsonEncode(left).compareTo(jsonEncode(right)));
    result[table] = rows;
  }
  return result;
}


Future<(double?, Object?)> _attemptConcurrentRefund(
  AppStore store,
  String saleId,
  String key,
) async {
  try {
    return (
      await store.commerce.refundSaleCash(
        saleId: saleId,
        amount: 30,
        idempotencyKey: key,
      ),
      null,
    );
  } catch (error) {
    return (null, error);
  }
}


Future<(AppStore, String)> _seedDiscountedReturnSale() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-return-discount-first',
    code: 'AUD-RETURN-DISC-1',
    stock: 0,
    price: 10,
    cost: 4,
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-return-discount-second',
    code: 'AUD-RETURN-DISC-2',
    stock: 0,
    price: 20,
    cost: 6,
  ));
  await store.commerce.createPurchase(
    supplierId: 'audit-return-discount-supplier',
    supplierName: 'Audit return discount supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-return-discount-first',
        productName: 'First item',
        quantity: 5,
        unitCost: 4,
      ),
      PurchaseItem(
        productId: 'audit-return-discount-second',
        productName: 'Second item',
        quantity: 5,
        unitCost: 6,
      ),
    ],
  );
  final sale = await store.commerce.createSale(
    customerId: 'audit-return-discount-customer',
    customerName: 'Audit return discount customer',
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    discount: 3,
    items: const <SaleItem>[
      SaleItem(
        productId: 'audit-return-discount-first',
        productName: 'First item',
        quantity: 1,
        unitPrice: 10,
      ),
      SaleItem(
        productId: 'audit-return-discount-second',
        productName: 'Second item',
        quantity: 1,
        unitPrice: 20,
      ),
    ],
  );
  return (store, sale.id);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'SAL-011.reversal partial return cash refund is capped by the credit note and posts matching journals',
    () async {
      final (store, saleId, drawerId) = await _seedReturnRefundSale();
      await store.commerce.settleSalePayment(
        saleId: saleId,
        amount: 30,
        paymentMethod: 'Cash',
        idempotencyKey: 'audit-return-cash-receipt',
      );
      expect(await _drawerBalance(drawerId), 1030);

      final creditNote = await store.commerce.returnSale(
        saleId,
        returnedQuantities: const <String, double>{
          'audit-return-cash-product': 1,
        },
      );
      expect(creditNote.amount, closeTo(10, 0.0001));
      expect(creditNote.items.single.quantity, 1);
      expect(
        await store.inventory.totalStockFromSqlite(
          'audit-return-cash-product',
        ),
        8,
      );
      expect(
        await store.commerce.refundableSaleCashAmount(saleId),
        closeTo(10, 0.0001),
      );
      expect(await _drawerBalance(drawerId), 1030);

      const refundKey = 'audit-return-cash-refund';
      final refunded = await store.commerce.refundSaleCash(
        saleId: saleId,
        amount: 30,
        idempotencyKey: refundKey,
      );
      expect(refunded, closeTo(10, 0.0001));
      expect(await _drawerBalance(drawerId), 1020);
      expect(await store.commerce.refundableSaleCashAmount(saleId), 0);

      final returnLines = await _journalLines('sale_return', creditNote.id);
      final refundReferenceId = '$saleId:$refundKey';
      final refundLines = await _journalLines(
        'sale_refund',
        refundReferenceId,
      );
      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final salesReturns =
          await AccountingService.resolveAccountRole('sales_returns');
      final salesTax =
          await AccountingService.resolveAccountRole('sales_tax');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final cashAccountRow = await SqliteMigrationManager.database!.customSelect(
        'SELECT account_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      final cashAccount = cashAccountRow.data['account_id'].toString();

      expect(returnLines, isNotEmpty);
      expect(
        _amount(returnLines, receivables, 'credit'),
        closeTo(10, 0.0001),
      );
      expect(
        _amount(returnLines, salesReturns, 'debit') +
            _amount(returnLines, salesTax, 'debit'),
        closeTo(10, 0.0001),
      );
      expect(_amount(returnLines, inventory, 'debit'), closeTo(4, 0.0001));
      expect(_amount(returnLines, cogs, 'credit'), closeTo(4, 0.0001));
      expect(refundLines, hasLength(2));
      expect(
        _amount(refundLines, receivables, 'debit'),
        closeTo(10, 0.0001),
      );
      expect(
        _amount(refundLines, cashAccount, 'credit'),
        closeTo(10, 0.0001),
      );

      final ledgerRefund = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT amount FROM cash_ledger_transactions
        WHERE type = 'refund' AND direction = 'out'
          AND reference_type = 'sale_refund' AND reference_id = ?
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(refundReferenceId)],
      ).get();
      expect(ledgerRefund, hasLength(1));
      expect((ledgerRefund.single.data['amount'] as num).toDouble(), 10);

      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-cash-customer',
        ),
        closeTo(0, 0.0001),
      );

      final beforeExcessRefund = await _refundSnapshot();
      final excessRefund = await store.commerce.refundSaleCash(
        saleId: saleId,
        amount: 30,
        idempotencyKey: 'audit-return-cash-refund-excess',
      );
      expect(excessRefund, 0);
      expect(await _drawerBalance(drawerId), 1020);
      expect(await _refundSnapshot(), beforeExcessRefund);
    },
  );

  test(
    'concurrent sale refunds cannot spend one return entitlement twice',
    () async {
      final (store, saleId, drawerId) = await _seedReturnRefundSale();
      await store.commerce.settleSalePayment(
        saleId: saleId,
        amount: 30,
        paymentMethod: 'Cash',
        idempotencyKey: 'audit-concurrent-return-receipt',
      );
      await store.commerce.returnSale(
        saleId,
        returnedQuantities: const <String, double>{
          'audit-return-cash-product': 1,
        },
      );

      final outcomes = await Future.wait<(double?, Object?)>([
        _attemptConcurrentRefund(
          store,
          saleId,
          'audit-concurrent-refund-a',
        ),
        _attemptConcurrentRefund(
          store,
          saleId,
          'audit-concurrent-refund-b',
        ),
      ]);
      final positiveAmounts = outcomes
          .where((outcome) =>
              outcome.$1 != null && outcome.$1! > 0.000001)
          .map((outcome) => outcome.$1!)
          .toList(growable: false);
      final errors =
          outcomes.where((outcome) => outcome.$2 != null).toList();
      expect(errors.every((outcome) => outcome.$2 is StateError), isTrue);
      expect(positiveAmounts, hasLength(1));
      expect(positiveAmounts.single, closeTo(10, 0.0001));

      final db = SqliteMigrationManager.database!;
      final refundIds = <String>[
        '$saleId:audit-concurrent-refund-a',
        '$saleId:audit-concurrent-refund-b',
      ];
      final cashRows = await db.customSelect(
        '''
        SELECT id, amount, reference_id FROM cash_ledger_transactions
        WHERE type = 'refund' AND direction = 'out'
          AND reference_type = 'sale_refund' AND deleted_at = ''
          AND reference_id IN (?, ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(refundIds[0]),
          Variable<String>(refundIds[1]),
        ],
      ).get();
      expect(cashRows, hasLength(1));
      expect((cashRows.single.data['amount'] as num).toDouble(), 10);

      final journalRows = await db.customSelect(
        '''
        SELECT id, reference_id FROM journal_entries
        WHERE reference_type = 'sale_refund'
          AND status = 'posted' AND deleted_at = ''
          AND reference_id IN (?, ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(refundIds[0]),
          Variable<String>(refundIds[1]),
        ],
      ).get();
      expect(journalRows, hasLength(1));
      final journalId = journalRows.single.data['id'].toString();
      final journalLineCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[Variable<String>(journalId)],
      ).getSingle();
      expect((journalLineCount.data['count'] as num).toInt(), 2);
      expect(await _drawerBalance(drawerId), 1020);
      expect(await store.commerce.refundableSaleCashAmount(saleId), 0);

      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-cash-customer',
        ),
        closeTo(0, 0.0001),
      );
    },
  );

  test(
    'partial return allocates invoice discount proportionally and keeps original cost',
    () async {
      final (store, saleId) = await _seedDiscountedReturnSale();
      final returned = await store.commerce.returnSale(
        saleId,
        returnedQuantities: const <String, double>{
          'audit-return-discount-second': 1,
        },
      );

      expect(returned.items, hasLength(1));
      expect(returned.items.single.productId, 'audit-return-discount-second');
      expect(returned.items.single.batchAllocations.single.unitCost, 6);
      expect(returned.amount, closeTo(18, 0.0001));
      expect(
        await store.inventory.totalStockFromSqlite(
          'audit-return-discount-first',
        ),
        4,
      );
      expect(
        await store.inventory.totalStockFromSqlite(
          'audit-return-discount-second',
        ),
        5,
      );

      final returnLines = await _journalLines('sale_return', returned.id);
      final receivables =
          await AccountingService.resolveAccountRole('accounts_receivable');
      final salesReturns =
          await AccountingService.resolveAccountRole('sales_returns');
      final salesTax =
          await AccountingService.resolveAccountRole('sales_tax');
      final cogs = await AccountingService.resolveAccountRole('cogs');
      final inventory =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      expect(
        _amount(returnLines, salesReturns, 'debit') +
            _amount(returnLines, salesTax, 'debit'),
        closeTo(18, 0.0001),
      );
      expect(_amount(returnLines, receivables, 'credit'), closeTo(18, 0.0001));
      expect(_amount(returnLines, inventory, 'debit'), closeTo(6, 0.0001));
      expect(_amount(returnLines, cogs, 'credit'), closeTo(6, 0.0001));

      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-discount-customer',
        ),
        closeTo(9, 0.0001),
      );
    },
  );

  test(
    'concurrent sale-refund retries with the same key keep one financial effect',
    () async {
      final (store, saleId, drawerId) = await _seedReturnRefundSale();
      await store.commerce.settleSalePayment(
        saleId: saleId,
        amount: 30,
        paymentMethod: 'Cash',
        idempotencyKey: 'audit-same-key-return-receipt',
      );
      await store.commerce.returnSale(
        saleId,
        returnedQuantities: const <String, double>{
          'audit-return-cash-product': 1,
        },
      );
      const key = 'audit-concurrent-same-key-refund';
      final outcomes = await Future.wait<(double?, Object?)>([
        _attemptConcurrentRefund(store, saleId, key),
        _attemptConcurrentRefund(store, saleId, key),
      ]);
      expect(outcomes.every((outcome) => outcome.$2 == null), isTrue);
      final positiveAmounts = outcomes
          .where((outcome) =>
              outcome.$1 != null && outcome.$1! > 0.000001)
          .map((outcome) => outcome.$1!)
          .toList(growable: false);
      expect(positiveAmounts.length, anyOf(1, 2));
      expect(
        positiveAmounts.every((amount) => (amount - 10).abs() < 0.0001),
        isTrue,
      );

      final db = SqliteMigrationManager.database!;
      final cashRows = await db.customSelect(
        '''
        SELECT id, amount, idempotency_key
        FROM cash_ledger_transactions
        WHERE type = 'refund' AND direction = 'out'
          AND reference_type = 'sale_refund'
          AND reference_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('$saleId:$key'),
        ],
      ).get();
      expect(cashRows, hasLength(1));
      expect((cashRows.single.data['amount'] as num).toDouble(), 10);
      final journalLines = await _journalLines('sale_refund', '$saleId:$key');
      expect(journalLines, hasLength(2));
      expect(await _drawerBalance(drawerId), 1020);
      expect(await store.commerce.refundableSaleCashAmount(saleId), 0);
      await store.accounting.refreshFromSqlite();
      expect(
        store.accounting.accountBalance(
          'customer',
          'audit-return-cash-customer',
        ),
        closeTo(0, 0.0001),
      );
    },
  );

  test(
    'sale refund cash-ledger failure rolls back journal and drawer then permits retry',
    () async {
      final (store, saleId, drawerId) = await _seedReturnRefundSale();
      await store.commerce.settleSalePayment(
        saleId: saleId,
        amount: 30,
        paymentMethod: 'Cash',
        idempotencyKey: 'audit-atomic-return-receipt',
      );
      await store.commerce.returnSale(
        saleId,
        returnedQuantities: const <String, double>{
          'audit-return-cash-product': 1,
        },
      );
      final db = SqliteMigrationManager.database!;
      const key = 'audit-atomic-sale-refund';
      await db.customStatement(
        '''
        CREATE TRIGGER fail_audit_sale_refund_cash_ledger
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.reference_type = 'sale_refund'
        BEGIN
          SELECT RAISE(ABORT, 'injected sale refund cash-ledger failure');
        END
        ''',
      );
      final before = await _refundSnapshot();
      Object? failure;
      try {
        await store.commerce.refundSaleCash(
          saleId: saleId,
          amount: 10,
          idempotencyKey: key,
        );
      } catch (error) {
        failure = error;
      }
      expect(failure, isNotNull);
      await db.customStatement(
        'DROP TRIGGER IF EXISTS fail_audit_sale_refund_cash_ledger',
      );
      expect(await _refundSnapshot(), before);
      expect(await _drawerBalance(drawerId), 1030);
      expect(
        await store.commerce.refundableSaleCashAmount(saleId),
        closeTo(10, 0.0001),
      );

      final retry = await store.commerce.refundSaleCash(
        saleId: saleId,
        amount: 10,
        idempotencyKey: key,
      );
      expect(retry, closeTo(10, 0.0001));
      expect(await _drawerBalance(drawerId), 1020);
      final cashRows = await db.customSelect(
        '''
        SELECT id, amount
        FROM cash_ledger_transactions
        WHERE type = 'refund' AND direction = 'out'
          AND reference_type = 'sale_refund'
          AND reference_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('$saleId:$key'),
        ],
      ).get();
      expect(cashRows, hasLength(1));
      expect((cashRows.single.data['amount'] as num).toDouble(), 10);
      expect(await _journalLines('sale_refund', '$saleId:$key'), hasLength(2));
      expect(await store.commerce.refundableSaleCashAmount(saleId), 0);
    },
  );

}
