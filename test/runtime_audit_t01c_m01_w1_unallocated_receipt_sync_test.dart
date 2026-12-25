import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.commerce.addOrUpdateCustomer(const Customer(
      id: 'm01-w1-cus004-sync-customer',
      name: 'M01 W1 unallocated receipt sync customer',
      phone: '',
      address: '',
    ));
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('CUS-004 sync snapshot carries the posted unallocated receipt', () async {
    const customerId = 'm01-w1-cus004-sync-customer';
    const requestKey = 'm01-w1-cus004-sync-receipt';
    await store.accounting.settleAccountPayment(
      accountType: 'customer',
      accountId: customerId,
      accountName: 'M01 W1 unallocated receipt sync customer',
      amount: 19.25,
      discount: 0.75,
      paymentMethod: 'Bank transfer',
      idempotencyKey: requestKey,
    );

    final chunks = await store.sync.exportSnapshotChunks(sectionIds: {
      UnifiedSnapshotCatalog.accountingAndReports.id,
      UnifiedSnapshotCatalog.cashAndAccounting.id,
    });
    final payload = store.sync.snapshotPayloadFromChunks(chunks);
    final receipts = (payload['receiptVouchers'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((row) => row['customer_id'] == customerId)
        .toList(growable: false);
    expect(receipts, hasLength(1));
    final receipt = receipts.single;
    expect(receipt['idempotency_key'], requestKey);
    expect(receipt['amount'], 19.25);
    expect(receipt['discount'], 0.75);
    expect(receipt['unallocated_amount'], 19.25);
    expect(receipt['status'], 'posted');

    final movementId = receipt['id'];
    final movements = (payload['accountTransactions'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .where((row) =>
            row['account_id'] == customerId &&
            row['reference_id'] == movementId &&
            row['transaction_type'] == 'paymentReceived')
        .toList(growable: false);
    expect(movements, hasLength(1));
    expect(movements.single['credit'], 20);
  });
}
