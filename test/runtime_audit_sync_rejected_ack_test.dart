import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/unified_sync_core_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'push ACK handling preserves explicit rejection and keeps legacy and mixed ACK semantics (R41)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final core = UnifiedSyncCoreService(store.sync);

      Future<String> createProductEvent(String id) async {
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(id: id, code: id, stock: 0),
        );
        final matching = store.sync.pendingChangesForTarget(
          'host',
          readyOnly: false,
        ).where((change) => change.entityType == 'product' &&
            change.entityId == id);
        expect(matching, hasLength(1));
        return matching.single.id;
      }

      String queueStatus(String changeId) => store.sync.queue
          .singleWhere((item) => item.changeId == changeId)
          .status;

      final rejectedId = await createProductEvent('audit-r41-all-rejected');
      await core.markPushRejected({rejectedId: 'Host policy rejected draft.'});
      await core.markPushAcknowledged(const <String>[],
          fallbackIds: [rejectedId]);
      expect(
        queueStatus(rejectedId),
        'rejected',
        reason: 'An explicit rejection must override empty-ACK fallback.',
      );

      final legacyId = await createProductEvent('audit-r41-legacy-ack');
      await core.markPushAcknowledged(const <String>[],
          fallbackIds: [legacyId]);
      expect(queueStatus(legacyId), 'synced');

      final mixedRejectedId =
          await createProductEvent('audit-r41-mixed-rejected');
      final acceptedId = await createProductEvent('audit-r41-mixed-accepted');
      await core.markPushRejected(
          {mixedRejectedId: 'Host policy rejected draft.'});
      await core.markPushAcknowledged([acceptedId],
          fallbackIds: [mixedRejectedId, acceptedId]);
      expect(queueStatus(mixedRejectedId), 'rejected');
      expect(queueStatus(acceptedId), 'synced');
    },
  );
}
