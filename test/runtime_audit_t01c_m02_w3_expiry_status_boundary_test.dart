import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 unsupported expiry batch status is rejected before dispatch', () async {
    final store = await support.readyPhase5SqliteStore();
    final before = store.sync.changes.where((event) =>
        event.entityType == 'inventory_batch' && event.operation == 'status').length;

    await expectLater(
      store.inventory.setExpiryBatchStatus('m02-w3-no-such-batch', 'recalled'),
      throwsA(isA<LocalizedDomainException>()),
    );

    expect(
      store.sync.changes.where((event) =>
          event.entityType == 'inventory_batch' && event.operation == 'status').length,
      before,
    );
  });
}
