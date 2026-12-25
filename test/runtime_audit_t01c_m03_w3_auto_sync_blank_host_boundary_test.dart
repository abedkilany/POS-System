import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('M03 automatic LAN sync leaves a pending change untouched with blank Host',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    await fixture.store.runtime.updateDeviceName('M03 blank Host boundary');
    await LanSyncSettings(
      host: ' \t ',
      port: 8787,
      autoSyncEnabled: true,
      intervalSeconds: 30,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-auto-sync-blank-host',
    ).save();
    final pending = fixture.store.sync
        .pendingChangesForTarget('host')
        .where((change) =>
            change.entityType == 'app_identity' &&
            change.payload['deviceName'] == 'M03 blank Host boundary')
        .toList();
    expect(pending, hasLength(1));
    final changeId = pending.single.id;
    final queueBefore = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).getSingle();

    final controller = UnifiedAutoLanSyncController(fixture.store);
    await controller.start();

    final queueAfter = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).getSingle();
    final beforeRows = jsonDecode(queueBefore.read<String>('value'))
        as List<dynamic>;
    final afterRows = jsonDecode(queueAfter.read<String>('value'))
        as List<dynamic>;
    final before = beforeRows.singleWhere((item) =>
        (item as Map<String, dynamic>)['changeId'] == changeId)
        as Map<String, dynamic>;
    final after = afterRows.singleWhere((item) =>
        (item as Map<String, dynamic>)['changeId'] == changeId)
        as Map<String, dynamic>;

    expect(after['status'], before['status']);
    expect(after['attempts'], before['attempts']);
    expect(after['status'], 'pending');
    expect(
      fixture.store.sync.pendingQueue.any((item) => item.changeId == changeId),
      isTrue,
    );
    await controller.stop();
  });
}
