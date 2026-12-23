import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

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
    await store.catalog.addOrUpdateSupplier(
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
    await store.catalog.addOrUpdateSupplier(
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
}
