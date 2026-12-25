import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP004-INVALID_BOUNDARY
  test('zero supplier payment is rejected without durable voucher side effects',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup004-boundary-supplier';
    const paymentKey = 'm01-w3-sup004-zero-payment';
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'M01 W3 boundary supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );

    await expectLater(
      store.accounting.settleAccountPayment(
        accountType: 'supplier',
        accountId: supplierId,
        accountName: 'M01 W3 boundary supplier',
        amount: 0,
        discount: 0,
        paymentMethod: 'Bank transfer',
        date: DateTime.utc(2030, 4, 20),
        idempotencyKey: paymentKey,
      ),
      throwsA(
        predicate<Object>(
          (error) => error.toString().contains('Payment amount must be greater than zero'),
        ),
      ),
    );

    final count = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = ?',
      variables: const <Variable<Object>>[Variable<String>(paymentKey)],
    ).getSingle();
    expect(count.read<int>('n'), 0);
  });
}
