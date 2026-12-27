import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<M03Fixture> _pendingIdentity() async {
  final fixture = await M03Fixture.open(
    role: DeviceRole.client,
    syncMode: SyncMode.lanOnly,
  );
  await LanSyncSettings(
    host: '127.0.0.1',
    port: 8787,
    autoSyncEnabled: false,
    hostModeEnabled: false,
    setupComplete: true,
    mode: LanSyncDeviceMode.client,
    secret: 'M03-maintenance-atomicity-secret',
  ).save();
  await fixture.store.sync.updateAppIdentityLocalOnly(
    fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
  );
  await fixture.store.runtime.updateDeviceName('M03 staged identity update');
  expect(fixture.store.sync.pendingChanges, hasLength(1));
  expect(fixture.store.sync.pendingQueue, hasLength(1));
  return fixture;
}

Future<Map<String, Object?>> _durable(M03Fixture fixture) async => {
  for (final table in ['sync_events', 'pending_sync_changes', 'sync_queue'])
    table: (await fixture.database.customSelect(
      'SELECT * FROM $table ORDER BY id',
    ).get()).map((row) => row.data).toList(),
  'sequence': await SyncSqliteStore.readSyncSequence(fixture.database),
};

Map<String, Object?> _visible(M03Fixture fixture) => {
  'changes': fixture.store.sync.pendingChanges.map((row) => row.toJson()).toList(),
  'queue': fixture.store.sync.queue.map((row) => row.toJson()).toList(),
  'sequence': fixture.store.sync.sequence,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-023 clear rolls back queue and pending event on SQLite abort', () async {
    final fixture = await _pendingIdentity();
    final before = await _durable(fixture);
    final visible = _visible(fixture);
    final changeId = fixture.store.sync.pendingChanges.single.id;
    await fixture.database.customStatement('''
      CREATE TRIGGER r7_abort_clear BEFORE DELETE ON pending_sync_changes
      WHEN OLD.event_id = '$changeId'
      BEGIN SELECT RAISE(ABORT, 'r7 clear abort'); END
    ''');
    await expectLater(
      fixture.store.sync.clearLocalOnlyPendingSyncChanges(), throwsA(anything),
    );
    expect(await _durable(fixture), before);
    expect(_visible(fixture), visible);
    await fixture.database.customStatement('DROP TRIGGER r7_abort_clear');
    expect(await fixture.store.sync.clearLocalOnlyPendingSyncChanges(), 1);
    expect(fixture.store.sync.pendingChanges, isEmpty);
    expect(fixture.store.sync.pendingQueue, isEmpty);
    final after = await _durable(fixture);
    expect(after['pending_sync_changes'], isEmpty);
    expect(after['sync_queue'], isEmpty);
    expect(after['sequence'], before['sequence']);
    expect(await fixture.store.sync.clearLocalOnlyPendingSyncChanges(), 0);
  });

  test('AUX-059 stale recovery leaves queue unchanged on SQLite abort', () async {
    final fixture = await _pendingIdentity();
    final changeId = fixture.store.sync.pendingChanges.single.id;
    await fixture.store.sync.markPushInProgress([changeId]);
    expect(fixture.store.sync.queue.single.status, 'inProgress');
    final before = await _durable(fixture);
    final visible = _visible(fixture);
    await fixture.database.customStatement('''
      CREATE TRIGGER r7_abort_recovery BEFORE INSERT ON sync_queue
      WHEN NEW.change_id = '$changeId' AND NEW.status = 'pending'
      BEGIN SELECT RAISE(ABORT, 'r7 recovery abort'); END
    ''');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await expectLater(
      fixture.store.sync.recoverStale(target: 'host', staleAfter: Duration.zero),
      throwsA(anything),
    );
    expect(await _durable(fixture), before);
    expect(_visible(fixture), visible);
    await fixture.database.customStatement('DROP TRIGGER r7_abort_recovery');
    await fixture.store.sync.recoverStale(target: 'host', staleAfter: Duration.zero);
    expect(fixture.store.sync.pendingQueue.single.status, 'pending');
    final rows = await fixture.database.customSelect(
      "SELECT status FROM sync_queue WHERE change_id = '$changeId'",
    ).getSingle();
    expect(rows.read<String>('status'), 'pending');
    expect((await _durable(fixture))['sync_events'], before['sync_events']);
  });

  test('AUX-082 loader reconciliation does not publish an aborted queue repair', () async {
    final fixture = await _pendingIdentity();
    final changeId = fixture.store.sync.pendingChanges.single.id;
    await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
    final before = await _durable(fixture);
    expect(before['sync_queue'], isEmpty);
    await fixture.database.customStatement('''
      CREATE TRIGGER r7_abort_reconcile BEFORE INSERT ON sync_queue
      WHEN NEW.change_id = '$changeId'
      BEGIN SELECT RAISE(ABORT, 'r7 reconciliation abort'); END
    ''');
    // The reload path catches/logs the reconciliation failure.
    await fixture.store.runtime.reloadAllAfterDatabaseChange();
    expect(fixture.store.sync.pendingChanges.single.id, changeId);
    expect(fixture.store.sync.pendingQueue, isEmpty);
    expect(await _durable(fixture), before);
    await fixture.database.customStatement('DROP TRIGGER r7_abort_reconcile');
    await fixture.store.runtime.reloadAllAfterDatabaseChange();
    expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
    final rows = await fixture.database.customSelect(
      "SELECT change_id FROM sync_queue WHERE change_id = '$changeId'",
    ).getSingle();
    expect(rows.read<String>('change_id'), changeId);
    expect((await _durable(fixture))['sync_events'], before['sync_events']);
  });
}
