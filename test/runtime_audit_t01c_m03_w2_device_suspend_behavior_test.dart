import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('suspend and resume persist access state without resetting peer cursor',
      () async {
    final fixture = await M03Fixture.open();
    const clientId = 'm03-w2-suspend-client';
    await SyncDeviceStateStore.recordPeerSyncResult(
      deviceId: clientId,
      transport: 'lan',
      appliedSequence: 17,
      ackSequence: 17,
    );

    await SyncDeviceAccessStore.suspend(clientId);
    expect(SyncDeviceAccessStore.isSuspended(clientId), isTrue);
    final suspendedRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(suspendedRows, hasLength(1));
    expect(suspendedRows.single.read<String>('value'), contains(clientId));

    await SyncDeviceAccessStore.resume(clientId);
    expect(SyncDeviceAccessStore.isSuspended(clientId), isFalse);
    final resumedRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('sync_monitoring_suspended_devices_v1'),
      ],
    ).get();
    expect(resumedRows, hasLength(1));
    expect(resumedRows.single.read<String>('value'), isNot(contains(clientId)));

    final peer = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((state) => state.deviceId == clientId);
    expect(peer.lastAckSequence, 17);
    expect(peer.lastAppliedSequence, 17);
  });
}
