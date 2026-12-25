import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('M03 host transfer queue persistence failure leaves a local split',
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
      secret: 'm03-host-transfer-failure',
    ).save();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_fail_host_transfer_queue_write
      BEFORE INSERT ON settings
      WHEN NEW.key = '${SyncSqliteStore.syncQueueKey}'
        AND NEW.value LIKE '%"status":"pending"%'
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected host transfer queue failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.requestHostTransfer(
        reason: 'M03 queue failure boundary',
      ),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('M03 injected host transfer queue failure'))),
    );

    final requestRow = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('host_transfer_request_v1'),
      ],
    ).getSingle();
    final queueRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).get();
    final request =
        jsonDecode(requestRow.read<String>('value')) as Map<String, dynamic>;
    final durableQueue = queueRows.isEmpty
        ? <dynamic>[]
        : jsonDecode(queueRows.single.read<String>('value')) as List<dynamic>;
    final memoryChange = fixture.store.sync.changes.lastWhere(
      (change) =>
          change.entityType == 'host_transfer' &&
          change.operation == 'request',
    );

    expect(request['status'], 'pending');
    expect(request['reason'], 'M03 queue failure boundary');
    expect(
      fixture.store.sync.pendingQueue
          .any((item) => item.changeId == memoryChange.id),
      isTrue,
    );
    expect(
      durableQueue.any((item) =>
          (item as Map<String, dynamic>)['changeId'] == memoryChange.id),
      isFalse,
    );
  });
}
