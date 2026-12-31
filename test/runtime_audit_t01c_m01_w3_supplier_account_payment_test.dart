import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

Future<int> _countRows(
  String table, {
  String where = '1 = 1',
  List<Variable<Object>> variables = const <Variable<Object>>[],
}) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: variables,
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

Future<AppStore> _restartSupplierStoreFromExistingSqlite() async {
  await phase5.shutdownPhase5SqliteStoreForTesting();
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  final db = SqliteMigrationManager.database;
  if (!status.sqliteFoundationReady || db == null) {
    throw StateError('Supplier payment SQLite restart did not restore the store.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  await LocalDatabaseService.initialize();
  final store = AppStore();
  await store.runtime.initialize();
  if (!await store.security.login('owner', 'OwnerPass123')) {
    throw StateError('Supplier payment owner session did not restore.');
  }
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!,
    currentRole: 'Admin',
    permissions: Set<String>.from(AppPermission.all),
    rememberLogin: true,
  );
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
      'supplier subledger payment replay with the same operation date keeps one unallocated payment',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-supplier-account';
    const amount = 17.25;
    const discount = 2.75;
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Account Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final db = SqliteMigrationManager.database!;

    // A zero payment is an invalid boundary and must leave no voucher behind.
    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 Account Supplier',
        amount: 0,
        paymentMethod: 'Bank transfer',
        notes: 'M01 W3 invalid zero payment',
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'vendor',
        accountId: supplierId,
        accountName: 'M01 W3 Account Supplier',
        amount: amount,
        paymentMethod: 'Bank transfer',
        notes: 'M01 W3 invalid supplier type',
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 Account Supplier',
        amount: double.nan,
        paymentMethod: 'Bank transfer',
        notes: 'M01 W3 invalid non-finite amount',
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 Account Supplier',
        amount: amount,
        discount: double.infinity,
        paymentMethod: 'Bank transfer',
        notes: 'M01 W3 invalid non-finite discount',
      ),
      throwsArgumentError,
    );
    final invalidRows = await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE supplier_id = ?',
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).getSingle();
    expect(invalidRows.read<int>('n'), 0);

    // The accounting subledger route supplies no invoice allocation. This
    // reaches the owning settleAccountPayment -> createPayment path.
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 Account Supplier',
      amount: amount,
      discount: discount,
      paymentMethod: 'Bank transfer',
      notes: 'M01 W3 payment on account',
      date: DateTime.utc(2026, 8, 19),
    );
    // The owning operation derives its default idempotency key from the
    // supplier, the supplied date and the current device. Repeating the same
    // operation date therefore replays the same supported identity.
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 Account Supplier',
      amount: amount,
      discount: discount,
      paymentMethod: 'Bank transfer',
      notes: 'M01 W3 payment on account',
      date: DateTime.utc(2026, 8, 19),
    );

    final vouchers = await db.customSelect(
      '''
      SELECT id, amount, discount, unallocated_amount, payment_method, idempotency_key
      FROM payment_vouchers
      WHERE supplier_id = ? AND deleted_at = '' AND status = 'posted'
      ''',
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).get();
    expect(vouchers, hasLength(1));
    final voucher = vouchers.single;
    final voucherId = voucher.read<String>('id');
    expect(voucher.read<double>('amount'), 17.25);
    expect(voucher.read<double>('discount'), 2.75);
    expect(voucher.read<double>('unallocated_amount'), amount);
    expect(voucher.read<String>('payment_method'), 'Bank transfer');
    expect(voucher.read<String>('idempotency_key'), isNotEmpty);

    final allocations = await db.customSelect(
      '''
      SELECT COUNT(*) AS n FROM payment_allocations
      WHERE voucher_type = 'payment' AND voucher_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    expect(allocations.read<int>('n'), 0);

    final ledgerRows = await db.customSelect(
      '''
      SELECT account_type, account_id, transaction_type, reference_id,
             debit, credit, payment_method
      FROM account_transactions
      WHERE account_type = 'supplier' AND account_id = ?
        AND transaction_type = 'paymentPaid' AND deleted_at = ''
      ''',
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).get();
    expect(ledgerRows, hasLength(1));
    final ledger = ledgerRows.single;
    expect(ledger.read<String>('reference_id'), voucherId);
    expect(ledger.read<double>('debit'), 20);
    expect(ledger.read<double>('credit'), 0);
    expect(ledger.read<String>('payment_method'), 'Bank transfer');

    final journalLines = await db.customSelect(
      '''
      SELECT jl.account_id, jl.debit, jl.credit
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'payment_voucher' AND je.reference_id = ?
        AND je.deleted_at = '' AND je.status = 'posted'
      ORDER BY jl.line_no
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).get();
    expect(journalLines.map((row) => (
      row.read<String>('account_id'),
      row.read<double>('debit'),
      row.read<double>('credit'),
    )), [
      ('acc_suppliers', 20, 0),
      ('acc_bank', 0, 17.25),
      ('acc_supplier_settlement_discount', 0, 2.75),
    ]);
  });

  test('supplier subledger payment requires supplier payment permission',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-supplier-restricted';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Restricted Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm01w3-payment-restricted',
        fullName: 'Supplier payment restricted',
        username: 'm01w3-payment-restricted',
        passwordHash: '',
        roleId: 'm01w3-supplier-viewer-role',
        extraPermissions: {AppPermission.suppliersView},
      ),
      currentRole: 'Supplier payment restricted',
      permissions: const {AppPermission.suppliersView},
      rememberLogin: false,
    );

    expect(store.security.hasPermission(AppPermission.suppliersView), isTrue);
    expect(store.security.hasPermission(AppPermission.suppliersPaymentManage), isFalse);
    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 Restricted Supplier',
        amount: 17.25,
        paymentMethod: 'Bank transfer',
        notes: 'M01 W3 restricted payment',
      ),
      throwsStateError,
    );
    final db = SqliteMigrationManager.database!;
    final rows = await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE supplier_id = ?',
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).getSingle();
    expect(rows.read<int>('n'), 0);
  });

  test('supplier on-account payment rolls back when journal posting fails',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-supplier-failure';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Failure Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final db = SqliteMigrationManager.database!;
    final eventsBefore = await _countRows('sync_events');
    final pendingBefore = await _countRows('pending_sync_changes');
    final queueBefore = await _countRows('sync_queue');
    await db.customStatement('''
      CREATE TEMP TRIGGER m01w3_fail_payment_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'payment_voucher'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 injected supplier journal failure');
      END
      ''');

    try {
      await expectLater(
        store.accounting.settleAccountPayment(
          accountType: 'supplier',
          accountId: supplierId,
          accountName: 'M01 W3 Failure Supplier',
          amount: 19.50,
          paymentMethod: 'Bank transfer',
          notes: 'M01 W3 injected journal failure',
          date: DateTime.utc(2026, 8, 20),
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('M01 W3 injected supplier journal failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER m01w3_fail_payment_journal');
    }

    expect(
      await _countRows('payment_vouchers',
          where: 'supplier_id = ?',
          variables: const <Variable<Object>>[
            Variable<String>(supplierId),
          ]),
      0,
    );
    expect(
      await _countRows('payment_allocations', where: "voucher_type = 'payment'"),
      0,
    );
    expect(
      await _countRows('account_transactions',
          where: "account_type = 'supplier' AND account_id = ?",
          variables: const <Variable<Object>>[
            Variable<String>(supplierId),
          ]),
      0,
    );
    expect(
      await _countRows('journal_entries',
          where: "reference_type = 'payment_voucher'"),
      0,
    );
    await store.accounting.ensureLoaded();
    expect(
      store.accounting.transactionsForAccount('supplier', supplierId),
      isEmpty,
    );
    // This failure occurs inside the voucher transaction, before the owning
    // AppStore method can flush its sync changes or queue items.
    expect(await _countRows('sync_events'), eventsBefore);
    expect(await _countRows('pending_sync_changes'), pendingBefore);
    expect(await _countRows('sync_queue'), queueBefore);
  });

  test('supplier on-account payments survive SQLite restart', () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-supplier-restart';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Restart Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 Restart Supplier',
      amount: 31.40,
      paymentMethod: 'Bank transfer',
      notes: 'M01 W3 durable on-account payment',
      date: DateTime.utc(2026, 8, 21),
    );

    final reopened = await _restartSupplierStoreFromExistingSqlite();
    addTearDown(() async {
      await reopened.runtime.prepareForShutdown();
      reopened.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await SqliteMigrationManager.resetForTesting();
    });
    await reopened.accounting.ensureLoaded();
    final visibleLedger = reopened.accounting.transactionsForAccount(
      'supplier',
      supplierId,
    );
    expect(visibleLedger, hasLength(1));
    expect(visibleLedger.single.type, 'paymentPaid');
    expect(visibleLedger.single.debit, 31.40);
    expect(visibleLedger.single.credit, 0);

    final voucher = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, amount, unallocated_amount, status
      FROM payment_vouchers WHERE supplier_id = ? AND deleted_at = ''
      ''',
      variables: const <Variable<Object>>[
        Variable<String>(supplierId),
      ],
    ).getSingle();
    expect(voucher.read<double>('amount'), 31.40);
    expect(voucher.read<double>('unallocated_amount'), 31.40);
    expect(voucher.read<String>('status'), 'posted');
    final voucherId = voucher.read<String>('id');
    final journal = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND deleted_at = '' AND status = 'posted'
      ''',
      variables: <Variable<Object>>[
        Variable<String>(voucherId),
      ],
    ).getSingle();
    expect(journal.read<int>('n'), 1);
  });

  test('concurrent supplier on-account payments persist both intents',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-supplier-concurrency';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Concurrent Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    Future<void> pay(double amount, DateTime date, String note) =>
        store.accounting.settleAccountPayment(
          accountType: 'supplier',
          accountId: supplierId,
          accountName: 'M01 W3 Concurrent Supplier',
          amount: amount,
          paymentMethod: 'Bank transfer',
          notes: note,
          date: date,
        );
    await Future.wait<void>(<Future<void>>[
      pay(11.25, DateTime.utc(2026, 8, 22, 10), 'M01 W3 concurrent payment A'),
      pay(13.75, DateTime.utc(2026, 8, 22, 11), 'M01 W3 concurrent payment B'),
    ]);

    final db = SqliteMigrationManager.database!;
    final vouchers = await db.customSelect(
      '''
      SELECT id, amount, unallocated_amount FROM payment_vouchers
      WHERE supplier_id = ? AND deleted_at = '' AND status = 'posted'
      ORDER BY amount
      ''',
      variables: const <Variable<Object>>[
        Variable<String>(supplierId),
      ],
    ).get();
    expect(vouchers, hasLength(2));
    expect(vouchers.map((row) => row.read<double>('amount')),
        <double>[11.25, 13.75]);
    expect(vouchers.map((row) => row.read<double>('unallocated_amount')),
        <double>[11.25, 13.75]);

    final ledger = await db.customSelect(
      '''
      SELECT debit, credit FROM account_transactions
      WHERE account_type = 'supplier' AND account_id = ?
        AND transaction_type = 'paymentPaid' AND deleted_at = ''
      ORDER BY debit
      ''',
      variables: const <Variable<Object>>[
        Variable<String>(supplierId),
      ],
    ).get();
    expect(ledger, hasLength(2));
    expect(ledger.map((row) => row.read<double>('debit')),
        <double>[11.25, 13.75]);
    expect(ledger.every((row) => row.read<double>('credit') == 0), isTrue);

    final journals = await db.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND deleted_at = ''
        AND status = 'posted'
      ''',
    ).getSingle();
    expect(journals.read<int>('n'), 2);
  });
}
