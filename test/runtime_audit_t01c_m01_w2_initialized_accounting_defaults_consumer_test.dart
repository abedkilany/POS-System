import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  test(
    'AUD-T01C-M01-W2-AUX074-CROSS initialized defaults reach voucher posting',
    () async {
      final database = VentioDriftDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await database.initializeFoundation();

      final seededDefaults = await database.customSelect(
        '''
        SELECT pa.id AS payment_account_id, pa.type, pa.account_id,
               pa.is_default, pa.name AS payment_name,
               bank.code AS bank_code, bank.name AS bank_name,
               receivable.account_id AS receivable_account_id,
               customer.code AS receivable_code, customer.name AS receivable_name
        FROM payment_accounts pa
        JOIN accounts bank ON bank.id = pa.account_id
        JOIN accounting_settings receivable
          ON receivable.key = 'role_accounts_receivable_account_id'
        JOIN accounts customer ON customer.id = receivable.account_id
        WHERE pa.id = 'pa_bank'
        ''',
      ).getSingle();
      expect(seededDefaults.read<String>('type'), 'bank');
      expect(seededDefaults.read<String>('account_id'), 'acc_bank');
      expect(seededDefaults.read<int>('is_default'), 1);
      expect(seededDefaults.read<String>('payment_name'), 'البنك / البطاقة');
      expect(seededDefaults.read<String>('bank_name'), 'البنك');
      expect(
        seededDefaults.read<String>('receivable_account_id'),
        'acc_customers',
      );
      expect(
        seededDefaults.read<String>('receivable_name'),
        'العملاء / الذمم المدينة',
      );

      const voucherId = 'm01-w2-aux074-seeded-default-consumer';
      final voucher = await PaymentVoucherService(database).createReceipt(
        id: voucherId,
        voucherNo: 'M01-W2-AUX074-RECEIPT',
        customerId: 'm01-w2-aux074-customer',
        customerName: 'M01 W2 default consumer customer',
        amount: 43,
        paymentMethod: 'Bank',
        date: DateTime.utc(2038, 4, 12),
      );
      expect(voucher.id, voucherId);

      final posted = await database.customSelect(
        '''
        SELECT je.status, je.reference_type, je.reference_id,
               jl.account_id, jl.account_code, jl.account_name,
               jl.debit, jl.credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'receipt_voucher' AND je.reference_id = ?
        ORDER BY jl.line_no
        ''',
        variables: <Variable<Object>>[Variable<String>(voucherId)],
      ).get();
      expect(posted, hasLength(2));
      expect(
        posted.every((row) => row.read<String>('status') == 'posted'),
        isTrue,
      );
      expect(
        posted.every(
          (row) => row.read<String>('reference_type') == 'receipt_voucher',
        ),
        isTrue,
      );
      expect(
        posted.every((row) => row.read<String>('reference_id') == voucherId),
        isTrue,
      );
      final bankLine = posted.singleWhere(
        (row) => row.read<String>('account_id') ==
            seededDefaults.read<String>('account_id'),
      );
      final receivableLine = posted.singleWhere(
        (row) => row.read<String>('account_id') ==
            seededDefaults.read<String>('receivable_account_id'),
      );
      expect(
        bankLine.read<String>('account_code'),
        seededDefaults.read<String>('bank_code'),
      );
      expect(
        bankLine.read<String>('account_name'),
        seededDefaults.read<String>('bank_name'),
      );
      expect((bankLine.read<num>('debit')).toDouble(), 43);
      expect((bankLine.read<num>('credit')).toDouble(), 0);
      expect(
        receivableLine.read<String>('account_code'),
        seededDefaults.read<String>('receivable_code'),
      );
      expect(
        receivableLine.read<String>('account_name'),
        seededDefaults.read<String>('receivable_name'),
      );
      expect((receivableLine.read<num>('debit')).toDouble(), 0);
      expect((receivableLine.read<num>('credit')).toDouble(), 43);
    },
  );
}
