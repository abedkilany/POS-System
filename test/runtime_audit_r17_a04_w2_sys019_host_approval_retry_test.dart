import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replayed Host approval reuses its receipt; new pending intent is distinct',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    const requestingDeviceId = 'r17-w2-transfer-replay-client';

    await Future.wait(<Future<void>>[
      fixture.store.sync.approveHostTransfer(requestingDeviceId),
      fixture.store.sync.approveHostTransfer(requestingDeviceId),
    ]);
    final afterFirst = fixture.store.sync.changes
          .where(
            (change) =>
            change.entityType == 'host_transfer' &&
                change.entityId == requestingDeviceId,
          )
        .toList(growable: false);
    expect(afterFirst, hasLength(2));
    final firstIds = afterFirst.map((change) => change.id).toSet();

    await fixture.store.sync.approveHostTransfer(requestingDeviceId);

    final afterReplay = fixture.store.sync.changes
          .where(
            (change) =>
            change.entityType == 'host_transfer' &&
                change.entityId == requestingDeviceId,
          )
        .toList(growable: false);
      expect(afterReplay, hasLength(2));
      expect(afterReplay.map((change) => change.id).toSet(), hasLength(2));
      expect(afterReplay.map((change) => change.operation).toSet(), <String>{
        'approve',
        'host_transfer_approved_pending_activation',
      });
      expect(
        afterReplay.where((change) => firstIds.contains(change.id)),
        hasLength(2),
      );
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
      final transferRequest =
          jsonDecode(
      LocalDatabaseService.getString('host_transfer_request_v1')!,
              )
              as Map<String, dynamic>;
    expect(transferRequest['requestingDeviceId'], requestingDeviceId);
    expect(transferRequest['status'], 'approved_pending_activation');

      final durableEvents = await fixture.database
          .customSelect(
      'SELECT operation FROM sync_events WHERE entity_type = ? AND entity_id = ? ORDER BY sequence',
      variables: <Variable<Object>>[
        const Variable<String>('host_transfer'),
        const Variable<String>(requestingDeviceId),
      ],
          )
          .get();
      expect(durableEvents, hasLength(2));
      final queueRow = await fixture.database
          .customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[
        const Variable<String>(SyncSqliteStore.syncQueueKey),
      ],
          )
          .getSingle();
      final durableQueue =
          jsonDecode(queueRow.read<String>('value')) as List<dynamic>;
      expect(
        durableQueue.whereType<Map<String, dynamic>>().where(
          (item) => afterReplay.any((change) => item['changeId'] == change.id),
        ),
        hasLength(2),
      );

      // A separately authorized request for the same target is a new intent.
      // Deliberately omit requestedAt to prove the durable receipt does not
      // depend on timestamps for identity.
      await LocalDatabaseService.setString(
        'host_transfer_request_v1',
        jsonEncode(<String, Object?>{
          'requestingDeviceId': requestingDeviceId,
          'status': 'pending',
        }),
      );
      await fixture.store.sync.approveHostTransfer(requestingDeviceId);
      final afterNewIntent = fixture.store.sync.changes
          .where(
            (change) =>
                change.entityType == 'host_transfer' &&
                change.entityId == requestingDeviceId,
          )
          .toList(growable: false);
      expect(afterNewIntent, hasLength(4));
    expect(
        afterNewIntent
            .map((change) => change.payload['requestId']?.toString())
            .whereType<String>()
            .toSet(),
        hasLength(2),
    );

    final settingsActions = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final approveAction = settingsActions.substring(
      settingsActions.indexOf('Future<void> _approveHostTransferFromUi()'),
        settingsActions.indexOf(
          'Future<void> _activateApprovedHostTransferFromUi()',
        ),
      );
      expect(
        approveAction,
        contains('widget.store.sync.approveHostTransfer(deviceId)'),
      );
    },
    );
}
