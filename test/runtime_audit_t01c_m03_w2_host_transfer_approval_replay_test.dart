import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-019 replayed Host approval records a second pair of events',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    const requestingDeviceId = 'M03-TRANSFER-REPLAY-CLIENT';

    await fixture.store.sync.approveHostTransfer(requestingDeviceId);
    final afterFirst = fixture.store.sync.changes
        .where((change) =>
            change.entityType == 'host_transfer' &&
            change.entityId == requestingDeviceId)
        .toList();
    expect(afterFirst, hasLength(2));
    await fixture.store.sync.approveHostTransfer(requestingDeviceId);

    final afterReplay = fixture.store.sync.changes
        .where((change) =>
            change.entityType == 'host_transfer' &&
            change.entityId == requestingDeviceId)
        .toList();
    expect(afterReplay, hasLength(4));
    expect(
      afterReplay.map((change) => change.operation).toSet(),
      <String>{'approve', 'host_transfer_approved_pending_activation'},
    );
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
    final transferRequest = jsonDecode(
      LocalDatabaseService.getString('host_transfer_request_v1')!,
    ) as Map<String, dynamic>;
    expect(transferRequest['requestingDeviceId'], requestingDeviceId);
    expect(transferRequest['status'], 'approved_pending_activation');
    final durableEvents = await fixture.database.customSelect(
      'SELECT operation FROM sync_events WHERE entity_type = ? AND entity_id = ? ORDER BY sequence',
      variables: const <Variable<Object>>[
        Variable.withString('host_transfer'),
        Variable.withString(requestingDeviceId),
      ],
    ).get();
    expect(
      durableEvents.map((row) => row.read<String>('operation')).toList(),
      <String>[
        'approve',
        'host_transfer_approved_pending_activation',
        'approve',
        'host_transfer_approved_pending_activation',
      ],
    );
  });
}
