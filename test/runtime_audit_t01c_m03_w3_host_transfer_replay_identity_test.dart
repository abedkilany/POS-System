import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('M03 replaying a Host transfer request records two local commands',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-host-transfer-replay',
    ).save();
    const reason = 'M03 replayed Host transfer request';

    await fixture.store.sync.requestHostTransfer(reason: reason);
    await fixture.store.sync.requestHostTransfer(reason: reason);

    final changesRow = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncChangesKey),
      ],
    ).getSingle();
    final queueRow = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).getSingle();
    final changes = jsonDecode(changesRow.read<String>('value'))
        as List<dynamic>;
    final queue = jsonDecode(queueRow.read<String>('value')) as List<dynamic>;
    final transferChanges = changes
        .map((change) => change as Map<String, dynamic>)
        .where((change) =>
            change['entityType'] == 'host_transfer' &&
            change['operation'] == 'request' &&
            (change['payload'] as Map<String, dynamic>)['reason'] == reason)
        .toList();
    final transferQueue = queue
        .map((item) => item as Map<String, dynamic>)
        .where((item) =>
            transferChanges.any((change) => change['id'] == item['changeId']))
        .toList();

    expect(transferChanges, hasLength(2));
    expect(transferChanges.map((change) => change['id']).toSet(), hasLength(2));
    expect(transferQueue, hasLength(2));
    expect(transferQueue.every((item) => item['status'] == 'pending'), isTrue);
  });
}
