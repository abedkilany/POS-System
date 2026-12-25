import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-FAILURE_ATOMICITY
  test('supplier payment rolls back its voucher when journal posting fails',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-atomicity-supplier';
    const paymentKey = 'm01-w3-sup004-atomicity-payment';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 atomicity supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final db = SqliteMigrationManager.database!;
    final voucherCountBefore = (await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers',
    ).getSingle()).read<int>('n');
    final journalCountBefore = (await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'payment_voucher'",
    ).getSingle()).read<int>('n');
    final allocationCountBefore = (await db.customSelect(
      "SELECT COUNT(*) AS n FROM payment_allocations WHERE voucher_type = 'payment'",
    ).getSingle()).read<int>('n');
    await db.customStatement('''
      CREATE TRIGGER m01_w3_reject_supplier_payment_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'payment_voucher'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 injected supplier payment journal failure');
      END
    ''');

    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 atomicity supplier',
        amount: 18.75,
        paymentMethod: 'Bank transfer',
        date: DateTime.utc(2030, 4, 20),
        idempotencyKey: paymentKey,
      ),
      throwsA(
        predicate<Object>(
          (error) => error.toString().contains(
            'M01 W3 injected supplier payment journal failure',
          ),
        ),
      ),
    );

    final vouchers = await db.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    final journals = await db.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'payment_voucher'",
    ).getSingle();
    final allocations = await db.customSelect(
      "SELECT COUNT(*) AS n FROM payment_allocations WHERE voucher_type = 'payment'",
    ).getSingle();
    expect(vouchers.read<int>('n'), voucherCountBefore);
    expect(journals.read<int>('n'), journalCountBefore);
    expect(allocations.read<int>('n'), allocationCountBefore);
  });
}
