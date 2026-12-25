import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-REVERSAL
  test('supplier payment reversal preserves the original and posts compensation',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-reversal-supplier';
    const paymentKey = 'm01-w3-sup004-reversal-payment';
    const reason = 'M01 W3 supplier payment correction';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 reversal supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 reversal supplier',
      amount: 12.50,
      discount: 2.50,
      paymentMethod: 'Bank transfer',
      date: DateTime.utc(2030, 4, 20),
      idempotencyKey: paymentKey,
    );

    final db = SqliteMigrationManager.database!;
    final voucher = await db.customSelect(
      'SELECT id FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    final voucherId = voucher.read<String>('id');
    final originalEntry = await db.customSelect(
      '''
      SELECT id FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    final service = PaymentVoucherService(db);
    expect(
      await service.reversePaymentVoucher(voucherId: voucherId, reason: reason),
      isTrue,
    );
    expect(
      await service.reversePaymentVoucher(voucherId: voucherId, reason: reason),
      isFalse,
    );

    final reversedVoucher = await db.customSelect(
      'SELECT status, reversal_reason FROM payment_vouchers WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    expect(reversedVoucher.read<String>('status'), 'reversed');
    expect(reversedVoucher.read<String>('reversal_reason'), reason);

    final compensation = await db.customSelect(
      '''
      SELECT id, status, reversed_entry_id FROM journal_entries
      WHERE reversed_entry_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(originalEntry.read<String>('id')),
      ],
    ).getSingle();
    expect(compensation.read<String>('status'), 'posted');
    final totals = await db.customSelect(
      '''
      SELECT COALESCE(SUM(debit), 0) AS debit,
             COALESCE(SUM(credit), 0) AS credit
      FROM journal_lines WHERE entry_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(compensation.read<String>('id'))],
    ).getSingle();
    expect(totals.read<double>('debit'), closeTo(15, 0.0001));
    expect(totals.read<double>('credit'), closeTo(15, 0.0001));
  });
}
