import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _customerId = 't01c-customer-account-receipt';
const _alphaReceipt = 't01c-customer-account-receipt-alpha';

Future<AppStore> _readyReceiptStore() async {
  final store = await support.readyPhase5SqliteStore();
  await store.commerce.addOrUpdateCustomer(Customer(
    id: _customerId,
    name: 'Customer account receipt fixture',
    phone: '',
    address: '',
  ));
  return store;
}

Future<void> _receiveIntent(
  AppStore store, {
  required String key,
  required double amount,
  double discount = 0,
}) => store.accounting.settleAccountPayment(
      accountType: 'customer',
      accountId: _customerId,
      accountName: 'Customer account receipt fixture',
      amount: amount,
      discount: discount,
      paymentMethod: 'Bank transfer',
      date: DateTime.utc(2030, 4, 20),
      idempotencyKey: key,
    );

Future<void> _receive(AppStore store) => _receiveIntent(
      store,
      key: _alphaReceipt,
      amount: 16.50,
      discount: 3.50,
    );

Future<int> _receiptCount() async {
  final db = SqliteMigrationManager.database!;
  final row = await db.customSelect(
    'SELECT COUNT(*) AS n FROM receipt_vouchers WHERE idempotency_key = ?',
    variables: const <Variable<Object>>[Variable<String>(_alphaReceipt)],
  ).getSingle();
  return row.read<int>('n');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('unallocated customer receipt replays one exact accounting result',
      () async {
    final store = await _readyReceiptStore();
    final db = SqliteMigrationManager.database!;
    await Future.wait([_receive(store), _receive(store)]);
    await _receive(store);

    expect(await _receiptCount(), 1);
    final voucher = await db.customSelect(
      '''
      SELECT id, customer_id, amount, discount, unallocated_amount, status
      FROM receipt_vouchers WHERE idempotency_key = ? AND deleted_at = ''
      ''',
      variables: const [Variable<String>(_alphaReceipt)],
    ).getSingle();
    final id = voucher.read<String>('id');
    expect(voucher.read<String>('customer_id'), _customerId);
    expect(voucher.read<double>('amount'), 16.50);
    expect(voucher.read<double>('discount'), 3.50);
    expect(voucher.read<double>('unallocated_amount'), 16.50);
    expect(voucher.read<String>('status'), 'posted');
    expect(await db.customSelect(
      "SELECT id FROM payment_allocations WHERE voucher_type = 'receipt' "
      "AND voucher_id = ? AND deleted_at = ''",
      variables: [Variable<String>(id)],
    ).get(), isEmpty);

    final movement = await db.customSelect(
      '''
      SELECT debit, credit, reference_id FROM account_transactions
      WHERE account_type = 'customer' AND account_id = ?
        AND transaction_type = 'paymentReceived' AND deleted_at = ''
      ''',
      variables: const [Variable<String>(_customerId)],
    ).getSingle();
    expect(movement.read<double>('debit'), 0);
    expect(movement.read<double>('credit'), 20);
    expect(movement.read<String>('reference_id'), id);

    final lines = await db.customSelect(
      '''
      SELECT jl.account_id, jl.debit, jl.credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = ?
        AND je.status = 'posted' AND je.deleted_at = ''
      ORDER BY jl.line_no
      ''',
      variables: [Variable<String>(id)],
    ).get();
    expect(lines.map((line) => (
      line.read<String>('account_id'),
      line.read<double>('debit'),
      line.read<double>('credit'),
    )), [
      ('acc_bank', 16.50, 0),
      ('acc_customer_settlement_discount', 3.50, 0),
      ('acc_customers', 0, 20),
    ]);
  });

  test('CUS-004.concurrency distinct unallocated receipts persist both postings',
      () async {
    final store = await _readyReceiptStore();
    final db = SqliteMigrationManager.database!;
    const firstKey = 't01c-customer-account-receipt-concurrent-a';
    const secondKey = 't01c-customer-account-receipt-concurrent-b';
    await Future.wait([
      _receiveIntent(store, key: firstKey, amount: 7.25),
      _receiveIntent(store, key: secondKey, amount: 4.25),
    ]);

    final vouchers = await db.customSelect(
      '''
      SELECT id, idempotency_key, amount, unallocated_amount, status
      FROM receipt_vouchers WHERE idempotency_key IN (?, ?) AND deleted_at = ''
      ORDER BY idempotency_key
      ''',
      variables: const [
        Variable<String>(firstKey),
        Variable<String>(secondKey),
      ],
    ).get();
    expect(vouchers.map((row) => (
      row.read<String>('idempotency_key'),
      row.read<double>('amount'),
      row.read<double>('unallocated_amount'),
      row.read<String>('status'),
    )), [
      (firstKey, 7.25, 7.25, 'posted'),
      (secondKey, 4.25, 4.25, 'posted'),
    ]);
    final receiptIds = vouchers.map((row) => row.read<String>('id')).toList();
    final effects = await db.customSelect(
      '''
      SELECT
        (SELECT COUNT(*) FROM journal_entries
         WHERE reference_type = 'receipt_voucher' AND reference_id IN (?, ?)
           AND status = 'posted' AND deleted_at = '') AS journals,
        (SELECT COUNT(*) FROM account_transactions
         WHERE account_type = 'customer' AND account_id = ?
           AND transaction_type = 'paymentReceived' AND reference_id IN (?, ?)
           AND deleted_at = '') AS movements,
        (SELECT COUNT(*) FROM payment_allocations
         WHERE voucher_type = 'receipt' AND voucher_id IN (?, ?)
           AND deleted_at = '') AS allocations
      ''',
      variables: [
        Variable<String>(receiptIds[0]),
        Variable<String>(receiptIds[1]),
        Variable<String>(_customerId),
        Variable<String>(receiptIds[0]),
        Variable<String>(receiptIds[1]),
        Variable<String>(receiptIds[0]),
        Variable<String>(receiptIds[1]),
      ],
    ).getSingle();
    expect(effects.data, {'journals': 2, 'movements': 2, 'allocations': 0});
    final ledger = await db.customSelect(
      '''
      SELECT SUM(credit) AS credits FROM account_transactions
      WHERE account_type = 'customer' AND account_id = ?
        AND transaction_type = 'paymentReceived' AND reference_id IN (?, ?)
        AND deleted_at = ''
      ''',
      variables: [
        Variable<String>(_customerId),
        Variable<String>(receiptIds[0]),
        Variable<String>(receiptIds[1]),
      ],
    ).getSingle();
    expect(ledger.read<double>('credits'), 11.50);
  });

  test('late customer ledger fault rolls back the unallocated receipt posting',
      () async {
    final store = await _readyReceiptStore();
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER t01c_abort_customer_receipt_ledger
      BEFORE INSERT ON account_transactions
      WHEN NEW.account_id = 't01c-customer-account-receipt'
        AND NEW.transaction_type = 'paymentReceived'
      BEGIN SELECT RAISE(ABORT, 't01c customer receipt ledger fault'); END
    ''');
    try {
      await expectLater(_receive(store), throwsA(predicate<Object>(
        (error) => error.toString().contains('t01c customer receipt ledger fault'),
      )));
      expect(await _receiptCount(), 0);
      final effects = await db.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM journal_entries
           WHERE reference_type = 'receipt_voucher') AS journals,
          (SELECT COUNT(*) FROM account_transactions
           WHERE account_id = 't01c-customer-account-receipt'
             AND transaction_type = 'paymentReceived') AS account_movements,
          (SELECT COUNT(*) FROM payment_allocations
           WHERE voucher_type = 'receipt') AS allocations
      ''').getSingle();
      expect(effects.data, {'journals': 0, 'account_movements': 0, 'allocations': 0});
    } finally {
      await db.customStatement('DROP TRIGGER t01c_abort_customer_receipt_ledger');
    }
    await _receive(store);
    expect(await _receiptCount(), 1);
  });

  test('customer view without payment permission leaves no account receipt',
      () async {
    final store = await _readyReceiptStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 't01c-customer-viewer',
        fullName: 'Customer viewer',
        username: 't01c-customer-viewer',
        passwordHash: '',
        roleId: 't01c-customer-reader-role',
        extraPermissions: {AppPermission.customersView},
      ),
      currentRole: 'Customer viewer',
      permissions: const {AppPermission.customersView},
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.customersView), isTrue);
    expect(store.security.hasPermission(AppPermission.customersPaymentManage), isFalse);
    await expectLater(_receive(store), throwsStateError);
    expect(await _receiptCount(), 0);
  });

  test('invalid unallocated receipt inputs leave customer records unchanged',
      () async {
    final store = await _readyReceiptStore();
    final db = SqliteMigrationManager.database!;
    Future<Map<String, Object?>> customerFootprint() async {
      final row = await db.customSelect(
        '''
        SELECT
          (SELECT COUNT(*) FROM receipt_vouchers WHERE customer_id = ?) AS vouchers,
          (SELECT COUNT(*) FROM account_transactions
           WHERE account_type = 'customer' AND account_id = ?) AS movements
        ''',
        variables: const [
          Variable<String>(_customerId),
          Variable<String>(_customerId),
        ],
      ).getSingle();
      return row.data;
    }

    final before = await customerFootprint();
    for (final (accountType, amount, discount) in [
      ('unsupported', 1.0, 0.0),
      ('customer', 0.0, 0.0),
      ('customer', -1.0, 2.0),
      ('customer', double.nan, 0.0),
      ('customer', 1.0, -0.01),
      ('customer', 1.0, double.infinity),
    ]) {
      await expectLater(
        store.accounting.settleAccountPayment(
          accountType: accountType,
          accountId: _customerId,
          accountName: 'Customer account receipt fixture',
          amount: amount,
          discount: discount,
          paymentMethod: 'Bank transfer',
          idempotencyKey: _alphaReceipt,
        ),
        throwsArgumentError,
      );
      expect(await customerFootprint(), before);
    }
    expect(await _receiptCount(), 0);

    await _receive(store);
    expect(await _receiptCount(), 1);
  });

  test('an unallocated customer receipt remains readable after store reopen',
      () async {
    final original = await _readyReceiptStore();
    await _receive(original);
    expect(await _receiptCount(), 1);

    await support.shutdownPhase5SqliteStoreForTesting();
    final foundation =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(foundation.sqliteFoundationReady, isTrue);
    final db = SqliteMigrationManager.database!;
    await LocalDatabaseService.useSqliteDatabaseForTesting(db);
    await LocalDatabaseService.initialize();

    final reopened = AppStore();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
    });
    await reopened.runtime.initialize(hydrateHeavyData: false);
    await reopened.accounting.ensureLoaded();

    expect(await _receiptCount(), 1);
    final voucher = await db.customSelect(
      'SELECT id, status, unallocated_amount FROM receipt_vouchers '
      'WHERE idempotency_key = ?',
      variables: const [Variable<String>(_alphaReceipt)],
    ).getSingle();
    final ledger = reopened.accounting.transactionsForAccount(
      'customer',
      _customerId,
    ).single;
    expect(voucher.read<String>('status'), 'posted');
    expect(voucher.read<double>('unallocated_amount'), 16.50);
    expect(ledger.referenceId, voucher.read<String>('id'));
    expect(ledger.type, 'paymentReceived');
    expect(ledger.debit, 0);
    expect(ledger.credit, 20);
  });
}
