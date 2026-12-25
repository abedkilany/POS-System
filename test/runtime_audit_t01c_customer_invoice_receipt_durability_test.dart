import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _customerName = 'Allocated receipt payer';
const _productId = 't01c-allocated-receipt-product';

Future<(AppStore, Sale, Sale)> _createUnpaidInvoices(String customerId) async {
  final store = await support.readyPhase5SqliteStore();
  await store.commerce.addOrUpdateCustomer(Customer(
    id: customerId, name: _customerName, phone: '', address: '',
  ));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: _productId, code: 'T01C-ALLOC-REC', name: 'Configured service item',
    stock: 0, price: 10, cost: 0,
  ).copyWith(trackStock: false));

  Future<Sale> invoice() => store.commerce.createSale(
    customerId: customerId,
    customerName: _customerName,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const [SaleItem(
      productId: _productId, productName: 'Configured service item',
      quantity: 1, unitPrice: 10,
    )],
  );

  final first = await invoice();
  final second = await invoice();
  expect(first.id, isNot(second.id));
  expect(first.balanceDue, 10);
  expect(second.balanceDue, 10);
  await store.accounting.refreshFromSqlite();
  expect(store.accounting.accountBalance('customer', customerId), 20);
  return (store, first, second);
}

Future<void> _receive(
  AppStore store,
  String identity,
  List<(Sale, double)> targets, {
  int seconds = 0,
}) => store.accounting.settleAccountPayment(
  accountType: 'customer',
  accountId: targets.first.$1.customerId,
  accountName: _customerName,
  amount: targets.fold<double>(0, (total, target) => total + target.$2),
  paymentMethod: 'Card',
  date: DateTime.utc(2030, 6, 1, 12, 0, seconds),
  idempotencyKey: identity,
  allocations: [
    for (final (sale, amount) in targets)
      PaymentAllocationDraft(
        referenceId: sale.id, referenceNumber: sale.invoiceNo,
        amount: amount, referenceAmount: amount, referenceCurrency: 'USD',
      ),
  ],
);

Future<String> _expectReceipt(
  String customerId,
  String requestKey,
  double total,
  List<(String, double)> expectedAllocations,
) async {
  final db = SqliteMigrationManager.database!;
  final vouchers =
      await PaymentVoucherService(db).listReceipts(customerId: customerId);
  expect(vouchers, hasLength(1));
  final voucher = vouchers.single;
  expect(voucher.idempotencyKey, requestKey);
  expect(voucher.status, 'posted');
  expect(voucher.amount, total);
  expect(voucher.unallocatedAmount, 0);
  expect(voucher.currency, 'USD');
  expect(voucher.allocations.map((item) => (
    item.referenceId, item.referenceAmount, item.status,
  )), unorderedEquals([
    for (final (id, amount) in expectedAllocations) (id, amount, 'active'),
  ]));

  final journal = await db.customSelect(
    '''
    SELECT SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
    FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
    GROUP BY je.id
    ''',
    variables: [Variable<String>(voucher.id)],
  ).getSingle();
  expect(journal.data, {'debit': total, 'credit': total});
  final movements = await db.customSelect(
    '''
    SELECT reference_id, debit, credit FROM account_transactions
    WHERE account_id = ? AND transaction_type = 'paymentReceived' AND deleted_at = ''
    ''',
    variables: [Variable<String>(customerId)],
  ).get();
  expect(movements.map((movement) => (
    movement.read<String>('reference_id'),
    movement.read<double>('debit'),
    movement.read<double>('credit'),
  )), unorderedEquals([
    for (final (id, amount) in expectedAllocations) (id, 0.0, amount),
  ]));
  return voucher.id;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('allocated account receipt keeps one identity on replay and SQLite reopen',
      () async {
    const customerId = 't01c-allocated-receipt-replay-payer';
    final (store, first, second) = await _createUnpaidInvoices(customerId);
    const key = 't01c-allocated-receipt-replay';
    await _receive(store, key, [(first, 10), (second, 2)]);
    final expected = [(first.id, 10.0), (second.id, 2.0)];
    final postedId = await _expectReceipt(customerId, key, 12, expected);

    await _receive(store, key, [(first, 10), (second, 2)]);
    expect(await _expectReceipt(customerId, key, 12, expected), postedId);

    await support.shutdownPhase5SqliteStoreForTesting();
    final persistence =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(persistence.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(
      SqliteMigrationManager.database!,
    );
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
    await restarted.commerce.ensureSalesLoaded();
    expect(await _expectReceipt(customerId, key, 12, expected), postedId);
    final restored = restarted.commerce.sales
        .where((sale) => sale.customerId == customerId);
    expect(restored.map((sale) => (sale.id, sale.paidAmount, sale.balanceDue)),
        unorderedEquals([(first.id, 10.0, 0.0), (second.id, 2.0, 8.0)]));
  });

  test('a late allocated receipt ledger failure rolls back both invoices', () async {
    const customerId = 't01c-allocated-receipt-fault-payer';
    final (store, first, second) = await _createUnpaidInvoices(customerId);
    const key = 't01c-allocated-receipt-late-fault';
    final db = SqliteMigrationManager.database!;
    Future<Map<String, Object?>> effects() async {
      final row = await db.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM receipt_vouchers WHERE customer_id = ?) AS vouchers,
          (SELECT COUNT(*) FROM payment_allocations
           WHERE reference_type = 'sale' AND reference_id IN (?, ?)) AS allocations,
          (SELECT COUNT(*) FROM journal_entries
           WHERE reference_type = 'receipt_voucher') AS journals,
          (SELECT COUNT(*) FROM account_transactions
           WHERE account_id = ? AND transaction_type = 'paymentReceived') AS movements,
          (SELECT COUNT(*) FROM sync_events) AS events,
          (SELECT COUNT(*) FROM pending_sync_changes) AS pending,
          (SELECT COUNT(*) FROM sync_queue) AS queue
        ''', variables: [
          Variable<String>(customerId),
          Variable<String>(first.id), Variable<String>(second.id),
          Variable<String>(customerId),
        ]).getSingle();
      return row.data;
    }

    final before = await effects();
    await db.customStatement('''
      CREATE TEMP TRIGGER t01c_abort_second_allocated_movement
      BEFORE INSERT ON account_transactions
      WHEN NEW.account_id = 't01c-allocated-receipt-fault-payer'
        AND NEW.transaction_type = 'paymentReceived' AND NEW.credit = 2
      BEGIN SELECT RAISE(ABORT, 't01c second receipt movement rejected'); END
    ''');
    try {
      await expectLater(_receive(store, key, [(first, 10), (second, 2)]),
        throwsA(predicate<Object>((error) =>
          error.toString().contains('t01c second receipt movement rejected'))));
      expect(await effects(), before);
      final invoices = await db.customSelect(
        'SELECT id, paid_amount, payment_status FROM sales WHERE id IN (?, ?)',
        variables: [Variable<String>(first.id), Variable<String>(second.id)],
      ).get();
      expect(invoices.map((row) => (
        row.read<String>('id'),
        row.read<double>('paid_amount'),
        row.read<String>('payment_status'),
      )), unorderedEquals([(first.id, 0.0, 'credit'), (second.id, 0.0, 'credit')]));
      expect(store.accounting.accountBalance('customer', customerId), 20);
    } finally {
      await db.customStatement('DROP TRIGGER t01c_abort_second_allocated_movement');
    }
    await _receive(store, key, [(first, 10), (second, 2)]);
    await _expectReceipt(customerId, key, 12, [(first.id, 10), (second.id, 2)]);
  });

  test('two overlapping allocated receipts cannot consume one invoice balance twice',
      () async {
    const customerId = 't01c-allocated-receipt-contention-payer';
    final (store, first, second) = await _createUnpaidInvoices(customerId);
    Future<(String, StateError?)> receive(String key, int seconds) async {
      try {
        await _receive(store, key, [(first, 6)], seconds: seconds);
        return (key, null);
      } on StateError catch (error) {
        return (key, error);
      }
    }

    final results = await Future.wait([
      receive('t01c-allocated-receipt-alpha', 0),
      receive('t01c-allocated-receipt-beta', 1),
    ]);
    final success = results.singleWhere((result) => result.$2 == null);
    final refusal = results.singleWhere((result) => result.$2 != null);
    expect(refusal.$2!.message,
        'Allocation exceeds remaining balance of ${first.invoiceNo}.');
    final db = SqliteMigrationManager.database!;
    final receiptId = await _expectReceipt(
      customerId,
      success.$1,
      6,
      [(first.id, 6)],
    );
    final requestRows = await db.customSelect(
      '''SELECT idempotency_key FROM receipt_vouchers
         WHERE idempotency_key IN (?, ?) AND deleted_at = ''
         ORDER BY idempotency_key''',
      variables: [Variable<String>(success.$1), Variable<String>(refusal.$1)],
    ).get();
    expect(requestRows.map((row) => row.read<String>('idempotency_key')),
        [success.$1]);
    final durablePosting = await db.customSelect(
      '''
      SELECT
        (SELECT COUNT(*) FROM journal_entries
         WHERE reference_type = 'receipt_voucher' AND reference_id = ?
           AND status = 'posted' AND deleted_at = '') AS journals,
        (SELECT COUNT(*) FROM payment_allocations
         WHERE voucher_type = 'receipt' AND voucher_id = ?
           AND deleted_at = '') AS allocations,
        (SELECT COUNT(*) FROM account_transactions
         WHERE account_id = ? AND reference_id = ?
           AND transaction_type = 'paymentReceived' AND deleted_at = '') AS movements
      ''',
      variables: [
        Variable<String>(receiptId),
        Variable<String>(receiptId),
        Variable<String>(customerId),
        Variable<String>(receiptId),
      ],
    ).getSingle();
    expect(
      durablePosting.data,
      {'journals': 1, 'allocations': 1, 'movements': 1},
    );
    final invoiceState = await db.customSelect(
      'SELECT id, paid_amount, payment_status FROM sales WHERE id IN (?, ?)',
      variables: [Variable<String>(first.id), Variable<String>(second.id)],
    ).get();
    expect(invoiceState.map((row) => (
      row.read<String>('id'), row.read<double>('paid_amount'), row.read<String>('payment_status'),
    )), unorderedEquals([(first.id, 6.0, 'partial'), (second.id, 0.0, 'credit')]));
  });

  test('allocated account receipt preserves exact links in its accounting snapshot',
      () async {
    const customerId = 't01c-allocated-receipt-snapshot-payer';
    final (store, first, second) = await _createUnpaidInvoices(customerId);
    const key = 't01c-allocated-receipt-snapshot';
    await _receive(store, key, [(first, 10), (second, 2)]);
    final id = await _expectReceipt(customerId, key, 12, [(first.id, 10), (second.id, 2)]);

    final chunks = await store.sync.exportSnapshotChunks(sectionIds: {
      UnifiedSnapshotCatalog.accountingAndReports.id,
      UnifiedSnapshotCatalog.cashAndAccounting.id,
    });
    final payload = store.sync.snapshotPayloadFromChunks(chunks);
    final receipts = (payload['receiptVouchers'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((row) => row['customer_id'] == customerId);
    expect(receipts, hasLength(1));
    expect(receipts.single, allOf(
      containsPair('id', id),
      containsPair('idempotency_key', key),
      containsPair('amount', 12),
      containsPair('unallocated_amount', 0),
      containsPair('status', 'posted'),
    ));
    final allocations = (payload['paymentAllocations'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((row) => row['voucher_type'] == 'receipt' && row['voucher_id'] == id);
    expect(allocations.map((row) => (
      row['reference_type'], row['reference_id'], row['reference_amount'], row['status'],
    )), unorderedEquals([
      ('sale', first.id, 10.0, 'active'), ('sale', second.id, 2.0, 'active'),
    ]));
    final ledger = (payload['accountTransactions'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((row) => row['accountId'] == customerId && row['type'] == 'paymentReceived');
    expect(ledger.map((row) => (row['referenceId'], row['credit'])),
        unorderedEquals([(first.id, 10.0), (second.id, 2.0)]));
  });
}
