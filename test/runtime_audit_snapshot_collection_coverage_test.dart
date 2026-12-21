import 'package:flutter_test/flutter_test.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'full snapshot keeps required business collection keys even when empty (R48)',
    () async {
      final store = await support.readyPhase5SqliteStore();

      final chunks = await store.sync.exportSnapshotChunks(
        kind: 'full_store',
      );
      final payload = store.sync.snapshotPayloadFromChunks(chunks);

      expect(
        payload.keys,
        containsAll(<String>[
          'creditNotes',
          'cashRefundAllocations',
          'warehouseTransferOrders',
          'inventoryStockDeficits',
          'inventoryDeficitSettlements',
        ]),
        reason:
            'Snapshot export must distinguish empty collections from omitted collections.',
      );
    },
  );
}
