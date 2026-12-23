import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('receipt posting consumes the configured receivable account role', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(SqliteMigrationManager.resetForTesting);

    final configuredReceivable = await AccountingService.createAccount(
      code: 'M01W2-AR',
      name: 'M01 W2 receivable control',
      type: 'asset',
      normalBalance: 'debit',
      parentId: 'acc_assets',
    );
    await AccountingService.updateAccountRole(
      roleKey: 'accounts_receivable',
      accountId: configuredReceivable.id,
    );
    await db.customInsert('''
      INSERT INTO cash_locations
        (id, code, name, type, account_id, current_balance, created_at,
         updated_at, store_id, branch_id, device_id)
      VALUES ('m01w2-cash', 'M01W2-CASH', 'M01 W2 cash', 'cash_drawer',
              'acc_cash', 0, '2026-08-19T12:00:00.000Z',
              '2026-08-19T12:00:00.000Z', 'store-1', 'main', 'dev-1')
      ''');

    await db.customInsert('''
      INSERT INTO cash_drawer_sessions
        (id, drawer_no, cash_location_id, opened_at, store_id, branch_id)
      VALUES ('m01w2-session', 'M01W2-SESSION', 'm01w2-cash',
              '2026-08-19T12:00:00.000Z', 'store-1', 'main')
      ''');

    final receipt = await PaymentVoucherService(db).createReceipt(
      id: 'm01w2-receipt',
      voucherNo: 'M01W2-RCPT',
      customerId: 'm01w2-customer',
      customerName: 'M01 W2 customer',
      amount: 23.45,
      paymentMethod: 'Cash',
      cashLocationId: 'm01w2-cash',
      cashDrawerSessionId: 'm01w2-session',
      storeId: 'store-1',
      branchId: 'main',
      deviceId: 'dev-1',
      date: DateTime.utc(2026, 8, 19),
    );

    // Expected independently: the cash side is debited by the receipt amount;
    // the configured customer-control role is credited by the same amount.
    final lines = await db.customSelect('''
      SELECT jl.account_id, jl.debit, jl.credit
      FROM journal_entries je
      JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = ?
      ORDER BY jl.line_no
      ''', variables: <Variable<Object>>[Variable<String>(receipt.id)]).get();
    expect(lines, hasLength(2));
    final cashLine = lines.singleWhere(
      (row) => row.read<String>('account_id') == 'acc_cash');
    final receivableLine = lines.singleWhere(
      (row) => row.read<String>('account_id') == configuredReceivable.id);
    expect(cashLine.read<double>('debit'), 23.45);
    expect(cashLine.read<double>('credit'), 0);
    expect(receivableLine.read<double>('debit'), 0);
    expect(receivableLine.read<double>('credit'), 23.45);
    expect(lines.fold<double>(0, (sum, row) => sum + row.read<double>('debit')),
        23.45);
    expect(lines.fold<double>(0, (sum, row) => sum + row.read<double>('credit')),
        23.45);
  });
}
