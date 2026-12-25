import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-065 failed compaction can split durable sync history tables',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    for (var index = 1; index <= 4; index += 1) {
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-compact-failure-$index',
          name: 'M03 compact failure $index',
          code: 'M03-COMPACT-FAIL-$index',
          price: 10,
          cost: 4,
          stock: 1,
          category: 'M03',
        ),
      );
    }
    final changes = fixture.store.sync.pendingChanges
        .where((change) => change.entityId.startsWith('m03-compact-failure-'))
        .toList();
    expect(changes, hasLength(4));
    await fixture.store.sync.markAcknowledged(changes.map((change) => change.id));
    final safeFloor = changes.map((change) => change.sequence).reduce(
          (left, right) => left > right ? left : right,
        );
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: 'M03-COMPACTION-PEER',
      transport: 'direct',
      ackSequence: safeFloor,
    );
    final beforeRows = await fixture.database.customSelect('''
      SELECT
        (SELECT COUNT(*) FROM sync_events) AS changes,
        (SELECT COUNT(*) FROM sync_queue) AS queue
    ''').getSingle();
    final beforeChangeCount = beforeRows.read<int>('changes');
    final beforeQueueCount = beforeRows.read<int>('queue');
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_compaction_queue_delete
      BEFORE DELETE ON sync_queue
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected sync queue compaction failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.compactSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 0,
        minChangesBeforeCompact: 2,
      ),
      throwsA(predicate<Object>((error) => error
          .toString()
          .contains('M03 injected sync queue compaction failure'))),
    );

    final afterRows = await fixture.database.customSelect('''
      SELECT
        (SELECT COUNT(*) FROM sync_events) AS changes,
        (SELECT COUNT(*) FROM sync_queue) AS queue
    ''').getSingle();
    expect(afterRows.read<int>('changes'), lessThan(beforeChangeCount));
    expect(afterRows.read<int>('queue'), beforeQueueCount);
    expect(fixture.store.sync.changes.length, lessThan(beforeChangeCount));
    expect(fixture.store.sync.queue.length, beforeQueueCount);
  });
}
