import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Host approval queue persistence failure leaves split transfer state',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(fixture.close);
    const targetDeviceId = 'r17-w2-approval-client';
    await fixture.database.customStatement('''
      CREATE TRIGGER r17_fail_host_approval_queue_write
      BEFORE INSERT ON settings
      WHEN NEW.key = '${SyncSqliteStore.syncQueueKey}'
        AND NEW.value LIKE '%"status":"pending"%'
      BEGIN
        SELECT RAISE(ABORT, 'R17 injected host approval queue failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.approveHostTransfer(targetDeviceId),
      throwsA(predicate<Object>((error) =>
          error.toString().contains('R17 injected host approval queue failure'))),
    );

    final approvedDevice = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'host_transfer_approved_device_v1'",
    ).getSingle();
    final requestRow = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'host_transfer_request_v1'",
    ).getSingle();
    final durableEvents = await fixture.database.customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND entity_id = ? AND operation IN ('approve', 'host_transfer_approved_pending_activation') ORDER BY operation",
      variables: <Variable<Object>>[
        const Variable<String>(targetDeviceId),
      ],
    ).get();
    final durableQueueRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
    ).get();
    final durableQueue = durableQueueRows.isEmpty
        ? <dynamic>[]
        : jsonDecode(durableQueueRows.single.read<String>('value'))
            as List<dynamic>;
    final approvalChanges = fixture.store.sync.changes
        .where((change) =>
            change.entityType == 'host_transfer' &&
            change.entityId == targetDeviceId &&
            (change.operation == 'approve' ||
                change.operation == 'host_transfer_approved_pending_activation'))
        .toList(growable: false);

    expect(approvedDevice.read<String>('value'), targetDeviceId);
    expect(
      (jsonDecode(requestRow.read<String>('value')) as Map<String, dynamic>)
          ['status'],
      'approved_pending_activation',
    );
    expect(approvalChanges, hasLength(2));
    expect(durableEvents, hasLength(2));
    expect(
      fixture.store.sync.pendingQueue
          .where((item) =>
              approvalChanges.any((change) => change.id == item.changeId))
          .length,
      2,
    );
    expect(
      durableQueue.whereType<Map<String, dynamic>>().where((item) =>
          approvalChanges.any((change) => item['changeId'] == change.id)),
      isEmpty,
    );
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);

    final settingsActions = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final approveAction = settingsActions.substring(
      settingsActions.indexOf('Future<void> _approveHostTransferFromUi()'),
      settingsActions.indexOf('Future<void> _activateApprovedHostTransferFromUi()'),
    );
    expect(approveAction, contains('widget.store.sync.approveHostTransfer(deviceId)'));
  });
}
