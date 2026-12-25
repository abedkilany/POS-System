import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // AUD-T01C-M01-W3-SUP004-RESTART
  test('supplier payment voucher and journal survive a SQLite reopen', () async {
    final directory = await Directory.systemTemp.createTemp(
      'm01-w3-sup004-restart-',
    );
    final file = File('${directory.path}/supplier-payment.sqlite');
    var db = VentioDriftDatabase(NativeDatabase(file));
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
      await directory.delete(recursive: true);
    });

    await PaymentVoucherService(db).createPayment(
      supplierId: 'm01-w3-sup004-restart-supplier',
      supplierName: 'M01 W3 restart supplier',
      amount: 26.40,
      discount: 0.60,
      currency: 'USD',
      paymentMethod: 'Bank transfer',
      idempotencyKey: 'm01-w3-sup004-restart-payment',
      date: DateTime.utc(2030, 4, 20),
    );
    final created = await db.customSelect(
      'SELECT id FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('m01-w3-sup004-restart-payment'),
      ],
    ).getSingle();
    final voucherId = created.read<String>('id');
    await db.close();

    db = VentioDriftDatabase(NativeDatabase(file));
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    final voucher = await db.customSelect(
      'SELECT supplier_id, amount, discount, status FROM payment_vouchers WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    expect(voucher.read<String>('supplier_id'), 'm01-w3-sup004-restart-supplier');
    expect(voucher.read<double>('amount'), 26.40);
    expect(voucher.read<double>('discount'), 0.60);
    expect(voucher.read<String>('status'), 'posted');

    final journal = await db.customSelect(
      '''
      SELECT id FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(voucherId)],
    ).getSingle();
    final lines = await db.customSelect(
      '''
      SELECT COALESCE(SUM(debit), 0) AS debit,
             COALESCE(SUM(credit), 0) AS credit
      FROM journal_lines WHERE entry_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(journal.read<String>('id'))],
    ).getSingle();
    expect(lines.read<double>('debit'), closeTo(27, 0.0001));
    expect(lines.read<double>('credit'), closeTo(27, 0.0001));
  });
}
