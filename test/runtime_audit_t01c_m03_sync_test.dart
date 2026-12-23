import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sync_change.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<SyncChange> _queueProduct(M03Fixture fixture, String id) async {
  await fixture.store.catalog.addOrUpdateProduct(Product(
    id: id,
    code: id.toUpperCase(),
    name: 'Fixture $id',
    price: 17,
    cost: 9,
    stock: 4,
    category: 'M03 sync fixture',
  ));
  return fixture.store.sync.pendingChanges.singleWhere((change) => change.entityId == id);
}

Future<List<List<Object?>>> _persistedSyncRows(M03Fixture fixture, String prefix) async {
  final rows = await fixture.database.customSelect('''
    SELECT events.entity_id, events.is_synced, queue.target, queue.status,
           pending.event_id IS NOT NULL AS is_pending
      FROM sync_events events
      LEFT JOIN sync_queue queue ON queue.change_id = events.id
      LEFT JOIN pending_sync_changes pending ON pending.event_id = events.id
     WHERE events.entity_id LIKE ?
     ORDER BY events.entity_id, queue.target
  ''', variables: [Variable<String>('$prefix%')]).get();
  return rows.map((row) => [
    row.read<String>('entity_id'), row.read<int>('is_synced'),
    row.readNullable<String>('target'), row.readNullable<String>('status'),
    row.read<int>('is_pending'),
  ]).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 two overlapping settlements handle the same local peer ACK once', () async {
    final fixture = await M03Fixture.open(syncMode: SyncMode.directConnected);
    final sync = fixture.store.sync;
    final acknowledged = await _queueProduct(fixture, 'm03-ack-1');
    final pending = await _queueProduct(fixture, 'm03-ack-2');
    expect(pending.sequence, greaterThan(acknowledged.sequence));
    expect(await _persistedSyncRows(fixture, 'm03-ack-'), [
      ['m03-ack-1', 0, 'host', 'pending', 1],
      ['m03-ack-2', 0, 'host', 'pending', 1],
    ]);
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: 'm03-fixture-ack-peer',
      transport: 'direct',
      ackSequence: acknowledged.sequence,
    );
    final settled = await Future.wait([
      sync.settleHostQueueThroughPeerAck(),
      sync.settleHostQueueThroughPeerAck(),
    ]);
    expect(settled, unorderedEquals([0, 1]));
    expect(await _persistedSyncRows(fixture, 'm03-ack-'), [
      ['m03-ack-1', 1, 'host', 'synced', 0],
      ['m03-ack-2', 0, 'host', 'pending', 1],
    ]);
    final afterSettlement = await fixture.database.customSelect('''
      SELECT events.synced_at, queue.updated_at FROM sync_events events
      JOIN sync_queue queue ON queue.change_id = events.id
      WHERE events.entity_id = 'm03-ack-1'
    ''').getSingle();
    expect(afterSettlement.read<String>('synced_at'), isNotEmpty);
    expect(await sync.settleHostQueueThroughPeerAck(), 0);
    final afterReplay = await fixture.database.customSelect('''
      SELECT events.synced_at, queue.updated_at FROM sync_events events
      JOIN sync_queue queue ON queue.change_id = events.id
      WHERE events.entity_id = 'm03-ack-1'
    ''').getSingle();
    expect(afterReplay.data, afterSettlement.data);
    expect(await _persistedSyncRows(fixture, 'm03-ack-'), [
      ['m03-ack-1', 1, 'host', 'synced', 0],
      ['m03-ack-2', 0, 'host', 'pending', 1],
    ]);
  });

  test('M03 overlapping compaction preserves the peer floor and pending rows in SQLite', () async {
    final fixture = await M03Fixture.open(syncMode: SyncMode.directConnected);
    final sync = fixture.store.sync;
    final oldest = await _queueProduct(fixture, 'm03-compact-1');
    final floor = await _queueProduct(fixture, 'm03-compact-2');
    final recent = await _queueProduct(fixture, 'm03-compact-3');
    final pending = await _queueProduct(fixture, 'm03-compact-4');
    expect(floor.sequence, greaterThan(oldest.sequence));
    expect(recent.sequence, greaterThan(floor.sequence));
    expect(pending.sequence, greaterThan(recent.sequence));
    await sync.markAcknowledged([oldest.id, floor.id, recent.id]);
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: 'm03-fixture-compaction-peer',
      transport: 'direct',
      ackSequence: floor.sequence,
    );
    expect(await _persistedSyncRows(fixture, 'm03-compact-'), [
      ['m03-compact-1', 1, 'host', 'synced', 0],
      ['m03-compact-2', 1, 'host', 'synced', 0],
      ['m03-compact-3', 1, 'host', 'synced', 0],
      ['m03-compact-4', 0, 'host', 'pending', 1],
    ]);
    final compactions = await Future.wait([
      sync.compactSyncedHistoryForMaintenance(keepRecentSyncedChanges: 1, minChangesBeforeCompact: 2),
      sync.compactSyncedHistoryForMaintenance(keepRecentSyncedChanges: 1, minChangesBeforeCompact: 2),
    ]);
    expect(compactions.map((result) => result['safeFloorSequence']), [floor.sequence, floor.sequence]);
    expect(compactions.map((result) => result['removedChanges']), unorderedEquals([0, 1]));
    expect(compactions.map((result) => result['removedQueue']), unorderedEquals([0, 2]));
    expect(await _persistedSyncRows(fixture, 'm03-compact-'), [
      ['m03-compact-2', 1, null, null, 0],
      ['m03-compact-3', 1, 'host', 'synced', 0],
      ['m03-compact-4', 0, 'host', 'pending', 1],
    ]);
  });
}
