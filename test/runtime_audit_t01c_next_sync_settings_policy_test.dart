import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-023 confirmed cleanup is device-local and durable', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final identityBefore = LocalDatabaseService.getString('app_identity_v1');
    await fixture.store.runtime.updateDeviceName('T01C pending local marker');
    final eventId = fixture.store.sync.pendingChanges.single.id;
    final beforeSequence = fixture.store.sync.sequence;
    final beforeIdentity = LocalDatabaseService.getString('app_identity_v1');
    final beforeLan = LanSyncSettings.load().toJson();
    final beforeDirect = DirectSyncSettings.load().toJson();
    expect(fixture.store.sync.pendingQueue, hasLength(1));

    final removed = await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

    expect(removed, 1);
    expect(fixture.store.sync.pendingChanges, isEmpty);
    expect(fixture.store.sync.pendingQueue, isEmpty);
    expect(fixture.store.sync.sequence, beforeSequence);
    expect(LocalDatabaseService.getString('app_identity_v1'), beforeIdentity);
    expect(LocalDatabaseService.getString('app_identity_v1'), isNotNull);
    expect(LanSyncSettings.load().toJson(), beforeLan);
    expect(DirectSyncSettings.load().toJson(), beforeDirect);
    final eventRows = await fixture.database.customSelect(
      'SELECT * FROM sync_events WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(eventId)],
    ).get();
    final pendingRows = await fixture.database.customSelect(
      'SELECT * FROM pending_sync_changes WHERE event_id = ?',
      variables: <Variable<Object>>[Variable<String>(eventId)],
    ).get();
    final queueRows = await fixture.database.customSelect(
      'SELECT * FROM sync_queue WHERE change_id = ?',
      variables: <Variable<Object>>[Variable<String>(eventId)],
    ).get();
    expect(eventRows, isEmpty);
    expect(pendingRows, isEmpty);
    expect(queueRows, isEmpty);
    expect(identityBefore, isNotNull);
  });

  test('SYS-023 and SYS-040 routes retain the approved local-only boundary', () {
    final pairing = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final settings = File(
      'lib/features/settings/settings_page_sync_configuration.dart',
    ).readAsStringSync();
    final clearStart = pairing.indexOf('Future<void> _clearInvalidPendingChanges()');
    final clear = pairing.substring(clearStart);
    final saveStart = settings.indexOf('Future<void> _saveSyncSettings()');
    final saveEnd = settings.indexOf('Future<void> _run(', saveStart);
    final save = settings.substring(saveStart, saveEnd);

    expect(clear, contains('requirePermission(AppPermission.syncManage)'));
    expect(clear, contains('clearLocalOnlyPendingSyncChanges()'));
    expect(clear, isNot(contains('UnifiedSyncFactory')));
    expect(clear, isNot(contains('send')));
    expect(save, contains('updateAppIdentityLocalOnly('));
    expect(save, contains('deviceRole: DeviceRole.host'));
    expect(save, contains('deviceRole: DeviceRole.client'));
    expect(save, contains("activeSyncTransport: activeTransport"));
    expect(save, contains('setActiveSyncTransport(activeTransport)'));
    expect(save, isNot(contains('broadcast')));
    expect(save, isNot(contains('sendSync')));
  });
}
