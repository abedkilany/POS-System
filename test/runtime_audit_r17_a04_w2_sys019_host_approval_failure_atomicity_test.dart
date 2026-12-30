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
    'AUD-T01C-NEXT-A04-SYS-019 approval queue fault preserves preimage and retry commits once',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(fixture.close);
    const targetDeviceId = 'r17-w2-approval-client';
    await fixture.database.customStatement('''
      CREATE TRIGGER r17_fail_host_approval_queue_write
      BEFORE INSERT ON sync_queue
      WHEN NEW.status = 'pending'
      BEGIN
        SELECT RAISE(ABORT, 'R17 injected host approval queue failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.approveHostTransfer(targetDeviceId),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'R17 injected host approval queue failure',
            ),
          ),
        ),
    );

      final approvedDevice = await fixture.database
          .customSelect(
            "SELECT value FROM local_key_values WHERE key = 'host_transfer_approved_device_v1'",
          )
          .get();
      final requestRows = await fixture.database
          .customSelect(
            "SELECT value FROM local_key_values WHERE key = 'host_transfer_request_v1'",
          )
          .get();
      final durableEvents = await fixture.database
          .customSelect(
      "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND entity_id = ? AND operation IN ('approve', 'host_transfer_approved_pending_activation') ORDER BY operation",
      variables: <Variable<Object>>[
        const Variable<String>(targetDeviceId),
      ],
          )
          .get();
    final approvalChanges = fixture.store.sync.changes
          .where(
            (change) =>
            change.entityType == 'host_transfer' &&
            change.entityId == targetDeviceId &&
            (change.operation == 'approve' ||
                    change.operation ==
                        'host_transfer_approved_pending_activation'),
          )
        .toList(growable: false);

      expect(approvedDevice, isEmpty);
      expect(requestRows, isEmpty);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        isNull,
      );
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        isNull,
      );
      expect(approvalChanges, isEmpty);
      expect(durableEvents, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);

    await fixture.database.customStatement(
      'DROP TRIGGER IF EXISTS r17_fail_host_approval_queue_write',
    );
    await fixture.store.sync.approveHostTransfer(targetDeviceId);
    final retriedApproval = fixture.store.sync.changes
        .where(
          (change) =>
              change.entityType == 'host_transfer' &&
              change.entityId == targetDeviceId,
        )
        .toList(growable: false);
    expect(retriedApproval, hasLength(2));
    expect(
      retriedApproval.map((change) => change.operation).toSet(),
      <String>{'approve', 'host_transfer_approved_pending_activation'},
    );
    final retriedEvents = await fixture.database.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'host_transfer' AND entity_id = ? ORDER BY sequence",
      variables: <Variable<Object>>[const Variable<String>(targetDeviceId)],
    ).get();
    expect(retriedEvents, hasLength(2));
    expect(fixture.store.sync.pendingQueue, hasLength(2));
    expect(
      LocalDatabaseService.getString('host_transfer_approved_device_v1'),
      targetDeviceId,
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
