import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-NORMAL
  // AUD-T01C-M01-W3-SUP004-CALCULATION
  // AUD-T01C-M01-W3-SUP004-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-SUP004-CROSS_MODULE
  // AUD-T01C-M01-W3-SUP004-RETRY_IDEMPOTENCY
  test('supplier payment persists the voucher and its balanced accounting entry',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-supplier';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 supplier payment fixture',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 supplier payment fixture',
      amount: 14.60,
      discount: 1.25,
      paymentMethod: 'Bank transfer',
      referenceNo: 'M01-W3-SUP004',
      date: DateTime.utc(2030, 4, 20),
      idempotencyKey: 'm01-w3-sup004-payment',
    );
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 supplier payment fixture',
      amount: 14.60,
      discount: 1.25,
      paymentMethod: 'Bank transfer',
      referenceNo: 'M01-W3-SUP004',
      date: DateTime.utc(2030, 4, 20),
      idempotencyKey: 'm01-w3-sup004-payment',
    );

    final db = SqliteMigrationManager.database!;
    final voucherRows = await db.customSelect(
      "SELECT id FROM payment_vouchers WHERE idempotency_key = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[
        Variable<String>('m01-w3-sup004-payment'),
      ],
    ).get();
    expect(voucherRows, hasLength(1));
    final voucher = await db.customSelect(
      '''
      SELECT id, supplier_id, amount, discount, unallocated_amount, status
      FROM payment_vouchers
      WHERE idempotency_key = ? AND deleted_at = ''
      ''',
      variables: const <Variable<Object>>[
        Variable<String>('m01-w3-sup004-payment'),
      ],
    ).getSingle();
    final voucherId = voucher.read<String>('id');
    expect(voucher.read<String>('supplier_id'), supplierId);
    expect(voucher.read<double>('amount'), 14.60);
    expect(voucher.read<double>('discount'), 1.25);
    expect(voucher.read<double>('unallocated_amount'), 14.60);
    expect(voucher.read<String>('status'), 'posted');

    final entry = await db.customSelect(
      '''
      SELECT id FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    final totals = await db.customSelect(
      '''
      SELECT COALESCE(SUM(debit), 0) AS debit,
             COALESCE(SUM(credit), 0) AS credit
      FROM journal_lines WHERE entry_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(entry.read<String>('id'))],
    ).getSingle();
    expect(totals.read<double>('debit'), closeTo(15.85, 0.0001));
    expect(totals.read<double>('credit'), closeTo(15.85, 0.0001));
    final postedEntries = await db.customSelect(
      '''
      SELECT COUNT(*) AS n FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    expect(postedEntries.read<int>('n'), 1);
  });
}
