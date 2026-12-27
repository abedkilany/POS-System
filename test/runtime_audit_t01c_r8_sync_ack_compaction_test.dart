import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sync_change.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _durable(M03Fixture fixture) async => {
  for (final table in ['sync_events', 'pending_sync_changes', 'sync_queue'])
    table: (await fixture.database.customSelect(
      'SELECT * FROM $table ORDER BY id',
    ).get()).map((row) => row.data).toList(),
  'sequence': await SyncSqliteStore.readSyncSequence(fixture.database),
};

Map<String, Object?> _visible(M03Fixture fixture) => {
  'changes': fixture.store.sync.changes.map((row) => row.toJson()).toList(),
  'queue': fixture.store.sync.queue.map((row) => row.toJson()).toList(),
  'sequence': fixture.store.sync.sequence,
};

Future<List<SyncChange>> _hostChanges(M03Fixture fixture) async {
  for (var i = 1; i <= 4; i++) {
    await fixture.store.catalog.addOrUpdateProduct(Product(
      id: 'r8-product-$i',
      name: 'R8 product $i',
      code: 'R8-PROD-$i',
      price: 10,
      cost: 4,
      stock: 1,
      category: 'R8',
    ));
  }
  final changes = fixture.store.sync.pendingChanges
      .where((change) => change.entityId.startsWith('r8-product-'))
      .toList()..sort((a, b) => a.sequence.compareTo(b.sequence));
  expect(changes, hasLength(4));
  expect(changes.every((change) => change.sequence > 0), isTrue);
  return changes;
}

Future<void> _peerFloor(int sequence) =>
    SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: 'R8-PEER',
      transport: 'direct',
      ackSequence: sequence,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-065 host compaction rolls back queue deletions with history', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host, syncMode: SyncMode.directConnected,
    );
    final changes = await _hostChanges(fixture);
    final eligible = changes.take(3).map((change) => change.id).toSet();
    await fixture.store.sync.markAcknowledged(eligible);
    await _peerFloor(changes[2].sequence);
    final before = await _durable(fixture);
    final visible = _visible(fixture);
    final failId = changes[1].id;
    await fixture.database.customStatement('''
      CREATE TRIGGER r8_abort_history BEFORE DELETE ON sync_events
      WHEN OLD.id = '$failId'
      BEGIN SELECT RAISE(ABORT, 'R8 history delete fault'); END
    ''');
    await expectLater(
      fixture.store.sync.compactSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 1, minChangesBeforeCompact: 0,
      ),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('R8 history delete fault'))),
    );
    expect(await _durable(fixture), before);
    expect(_visible(fixture), visible);
    await fixture.database.customStatement('DROP TRIGGER r8_abort_history');
    await fixture.store.sync.compactSyncedHistoryForMaintenance(
      keepRecentSyncedChanges: 1, minChangesBeforeCompact: 0,
    );
    final remaining = fixture.store.sync.changes.map((change) => change.id).toSet();
    expect(remaining, isNot(contains(changes[0].id)));
    expect(remaining, isNot(contains(changes[1].id)));
    expect(remaining, containsAll([changes[2].id, changes[3].id]));
    expect(fixture.store.sync.queue.any((item) =>
        item.changeId == changes[3].id && !item.isSynced), isTrue);
    final durable = await _durable(fixture);
    expect(durable['sequence'], before['sequence']);
    final rows = await fixture.database.customSelect(
      "SELECT id FROM sync_events WHERE id = '$failId'",
    ).get();
    expect(rows, isEmpty);
  });

  test('AUX-065 client stale queue cleanup rolls back on SQLite abort', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client, syncMode: SyncMode.lanOnly,
    );
    await LanSyncSettings(
      host: '127.0.0.1', port: 8787,
      autoSyncEnabled: false, hostModeEnabled: false, setupComplete: true,
      mode: LanSyncDeviceMode.client, secret: 'R8-client-fixture-secret',
    ).save();
    await fixture.store.sync.updateAppIdentityLocalOnly(
      fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
    );
    await fixture.store.runtime.updateDeviceName('R8 local draft');
    final draft = fixture.store.sync.pendingChanges.single;
    expect(draft.sequence, 0);
    await fixture.store.sync.markAcknowledged([draft.id]);
    expect(fixture.store.sync.queue.single.isSynced, isTrue);
    final before = await _durable(fixture);
    final visible = _visible(fixture);
    await fixture.database.customStatement('''
      CREATE TRIGGER r8_abort_client_queue BEFORE DELETE ON sync_queue
      WHEN OLD.change_id = '${draft.id}'
      BEGIN SELECT RAISE(ABORT, 'R8 client queue fault'); END
    ''');
    await expectLater(
      fixture.store.sync.compactClientSyncedHistoryForMaintenance(
        keepRecentSyncedChanges: 0,
      ),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('R8 client queue fault'))),
    );
    expect(await _durable(fixture), before);
    expect(_visible(fixture), visible);
    await fixture.database.customStatement('DROP TRIGGER r8_abort_client_queue');
    await fixture.store.sync.compactClientSyncedHistoryForMaintenance(
      keepRecentSyncedChanges: 0,
    );
    expect(fixture.store.sync.queue, isEmpty);
    expect((await _durable(fixture))['sync_queue'], isEmpty);
    expect((await _durable(fixture))['sequence'], before['sequence']);
  });

  test('AUX-066 peer settlement rolls back events pending rows and queue', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host, syncMode: SyncMode.directConnected,
    );
    final changes = await _hostChanges(fixture);
    await _peerFloor(changes[1].sequence);
    final before = await _durable(fixture);
    final visible = _visible(fixture);
    final failId = changes[1].id;
    await fixture.database.customStatement('''
      CREATE TRIGGER r8_abort_ack BEFORE INSERT ON sync_queue
      WHEN NEW.change_id = '$failId' AND NEW.status = 'synced'
      BEGIN SELECT RAISE(ABORT, 'R8 queue settlement fault'); END
    ''');
    await expectLater(
      fixture.store.sync.settleHostQueueThroughPeerAck(),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('R8 queue settlement fault'))),
    );
    expect(await _durable(fixture), before);
    expect(_visible(fixture), visible);
    await fixture.database.customStatement('DROP TRIGGER r8_abort_ack');
    expect(await fixture.store.sync.settleHostQueueThroughPeerAck(), 2);
    final byId = {for (final change in fixture.store.sync.changes) change.id: change};
    expect(byId[changes[0].id]!.isSynced, isTrue);
    expect(byId[changes[1].id]!.isSynced, isTrue);
    expect(byId[changes[2].id]!.isSynced, isFalse);
    expect(byId[changes[3].id]!.isSynced, isFalse);
    final rows = await fixture.database.customSelect(
      "SELECT is_synced FROM sync_events WHERE id = '$failId'",
    ).getSingle();
    expect(rows.read<int>('is_synced'), 1);
    final pendingRows = await fixture.database.customSelect(
      "SELECT id FROM pending_sync_changes WHERE event_id = '$failId'",
    ).get();
    expect(pendingRows, isEmpty);
    final queueRows = await fixture.database.customSelect(
      "SELECT status FROM sync_queue WHERE change_id = '$failId'",
    ).getSingle();
    expect(queueRows.read<String>('status'), 'synced');
    expect((await _durable(fixture))['sequence'], before['sequence']);
    expect(await fixture.store.sync.settleHostQueueThroughPeerAck(), 0);
  });
}
