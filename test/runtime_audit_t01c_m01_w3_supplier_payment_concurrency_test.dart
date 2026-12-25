import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-CONCURRENCY
  test('overlapping identical supplier payments preserve one voucher and journal',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-concurrent-supplier';
    const paymentKey = 'm01-w3-sup004-concurrent-payment';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 concurrent payment supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    Future<void> pay() => store.accounting.settleAccountPayment(
          accountType: 'supplier',
          accountId: supplierId,
          accountName: 'M01 W3 concurrent payment supplier',
          amount: 21.40,
          discount: 0.60,
          paymentMethod: 'Bank transfer',
          date: DateTime.utc(2030, 4, 20),
          idempotencyKey: paymentKey,
        );
    await Future.wait<void>(<Future<void>>[pay(), pay()]);

    final db = SqliteMigrationManager.database!;
    final vouchers = await db.customSelect(
      'SELECT id FROM payment_vouchers WHERE idempotency_key = ? AND deleted_at = \'\'',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).get();
    expect(vouchers, hasLength(1));
    final journals = await db.customSelect(
      '''
      SELECT id FROM journal_entries
      WHERE reference_type = 'payment_voucher' AND reference_id = ?
        AND status = 'posted' AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(vouchers.single.read<String>('id')),
      ],
    ).get();
    expect(journals, hasLength(1));
  });
}
