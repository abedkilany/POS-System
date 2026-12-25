import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-020 failed local activation splits Direct and durable identity',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    final deviceId = fixture.store.sync.deviceId;
    final oldHostDeviceId = fixture.store.runtime.identity.hostDeviceId;
    await LocalDatabaseService.setString(
      'host_transfer_approved_device_v1',
      deviceId,
    );
    final settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://m03-host-transfer.example',
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'POST' &&
          request.url.path == '/api/sync/host-transfer/activate') {
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('unexpected request', 404);
    });

    final remote = await DirectControlPlaneService(
      fixture.store,
      client: client,
    ).activateHostTransfer(settings);
    expect(remote.ok, isTrue);
    expect(requests, hasLength(1));
    expect(jsonDecode(requests.single.body), <String, Object?>{
      'storeId': fixture.store.runtime.identity.storeId,
      'branchId': fixture.store.runtime.identity.branchId,
      'newHostDeviceId': deviceId,
    });

    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_identity_insert
      BEFORE INSERT ON settings
      WHEN NEW.key = 'app_identity_v1'
      BEGIN SELECT RAISE(ABORT, 'injected identity persistence failure'); END
    ''');
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_identity_update
      BEFORE UPDATE ON settings
      WHEN OLD.key = 'app_identity_v1'
      BEGIN SELECT RAISE(ABORT, 'injected identity persistence failure'); END
    ''');
    await expectLater(
      fixture.store.sync.activateApprovedHostTransfer(),
      throwsA(isA<Exception>()),
    );

    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
    expect(
      LocalDatabaseService.getString('host_transfer_approved_device_v1'),
      deviceId,
    );
    final durableIdentity = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('app_identity_v1'),
      ],
    ).getSingle();
    final persisted = jsonDecode(durableIdentity.read<String>('value'))
        as Map<String, dynamic>;
    expect(persisted['deviceRole'], 'client');
    expect(persisted['hostDeviceId'], oldHostDeviceId);
  });
}
