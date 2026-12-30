import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('same Host-transfer request ID replays one local outbox command',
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
      secret: 'r17-settings-transfer-replay',
    ).save();

    const requestId = 'r18-sys018-same-intent';
    const reason = 'same approved host-transfer intent';
    await fixture.store.sync.requestHostTransfer(
      reason: reason,
      requestId: requestId,
    );
    await fixture.store.sync.requestHostTransfer(
      reason: reason,
      requestId: requestId,
    );

    final transferChanges = fixture.store.sync.pendingChanges
        .where((change) =>
            change.entityType == 'host_transfer' &&
            change.operation == 'request')
        .toList(growable: false);
    expect(transferChanges, hasLength(1));
    expect(
      transferChanges.every((change) =>
          change.payload['reason'] ==
          reason),
      isTrue,
    );
    final matchingQueueItems = fixture.store.sync.pendingQueue
        .where((item) => transferChanges.any((change) => change.id == item.changeId))
        .toList(growable: false);
    expect(matchingQueueItems, hasLength(1));

    final durableEvents = await fixture.database.customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND operation = 'request' ORDER BY id",
    ).get();
    final durableQueueRow = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).getSingle();
    final durableQueue = jsonDecode(durableQueueRow.read<String>('value'))
        as List<dynamic>;
    final durableTransferQueue = durableQueue
        .whereType<Map<String, dynamic>>()
        .where((item) => transferChanges.any(
            (change) => item['changeId'] == change.id))
        .toList(growable: false);

    expect(durableEvents, hasLength(1));
    expect(durableTransferQueue, hasLength(1));
  });
}
