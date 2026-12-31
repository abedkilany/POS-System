import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reversing supplier on-account payment preserves linked history',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const supplierId = 'm01w3-reversal-supplier';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'M01 W3 Reversal Supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    await store.accounting.settleAccountPayment(
      accountType: 'supplier',
      accountId: supplierId,
      accountName: 'M01 W3 Reversal Supplier',
      amount: 23.40,
      discount: 1.60,
      paymentMethod: 'Bank transfer',
      notes: 'M01 W3 reversal witness',
      date: DateTime.utc(2026, 8, 25),
    );
    final db = SqliteMigrationManager.database!;
    final voucherRow = await db.customSelect(
      "SELECT id, status FROM payment_vouchers WHERE supplier_id = ? "
      "AND notes = 'M01 W3 reversal witness' AND deleted_at = ''",
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).getSingle();
    final voucherId = voucherRow.read<String>('id');
    expect(voucherRow.read<String>('status'), 'posted');

    final service = PaymentVoucherService(db);
    expect(
      await service.reversePaymentVoucher(
        voucherId: voucherId,
        reason: 'M01 W3 reversal witness',
        createdBy: 'M01 W3 test actor',
      ),
      isTrue,
    );
    expect(
      await service.reversePaymentVoucher(
        voucherId: voucherId,
        reason: 'M01 W3 replayed reversal',
        createdBy: 'M01 W3 test actor',
      ),
      isFalse,
    );

    final finalVoucher = await db.customSelect(
      'SELECT status, reversal_reason FROM payment_vouchers WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    expect(finalVoucher.read<String>('status'), 'reversed');
    expect(finalVoucher.read<String>('reversal_reason'),
        'M01 W3 reversal witness');

    final movements = await db.customSelect(
      '''
      SELECT id, transaction_type, reference_id, debit, credit
      FROM account_transactions
      WHERE account_type = 'supplier' AND account_id = ?
        AND reference_id = ? AND deleted_at = ''
      ORDER BY transaction_type
      ''',
      variables: <Variable<Object>>[
        const Variable<String>(supplierId),
        Variable<String>(voucherId),
      ],
    ).get();
    final original = movements
        .where((row) => row.read<String>('transaction_type') == 'paymentPaid')
        .single;
    final reversal = movements
        .where((row) => row.read<String>('transaction_type') == 'paymentReversal')
        .single;
    expect(original.read<double>('debit'), 25);
    expect(original.read<double>('credit'), 0);
    expect(reversal.read<double>('debit'), 0);
    expect(reversal.read<double>('credit'), 25);
    expect(reversal.read<String>('id'), '${original.read<String>('id')}-reversal');

    final journal = await db.customSelect(
      '''
      SELECT id, reference_type, reversed_entry_id
      FROM journal_entries
      WHERE reference_id = ? AND deleted_at = '' AND status = 'posted'
      ORDER BY reference_type
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).get();
    final originalJournal = journal
        .where((row) => row.read<String>('reference_type') == 'payment_voucher')
        .single;
    final reversalJournal = journal
        .where((row) =>
            row.read<String>('reference_type') == 'payment_voucher_reversal')
        .single;
    expect(reversalJournal.read<String>('reversed_entry_id'),
        originalJournal.read<String>('id'));
    expect(movements, hasLength(2));
    expect(journal, hasLength(2));
  });
}
