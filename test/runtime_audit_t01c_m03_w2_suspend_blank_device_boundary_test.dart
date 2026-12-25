import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-024 blank device id reaches Direct suspend boundary', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'https://m03-suspend-boundary.example',
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('deviceId is required', 400);
    });

    final result = await DirectControlPlaneService(
      fixture.store,
      client: client,
    ).setDeviceSuspended(settings, '   ', suspended: true);

    expect(result.ok, isFalse);
    expect(result.message, contains('400'));
    expect(requests, hasLength(1));
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/sync/device-suspend');
    expect(jsonDecode(requests.single.body), <String, Object?>{
      'storeId': fixture.store.runtime.identity.storeId,
      'branchId': fixture.store.runtime.identity.branchId,
      'deviceId': '   ',
      'suspended': true,
    });
    expect(SyncDeviceAccessStore.isSuspended(''), isFalse);
    expect(SyncDeviceAccessStore.suspendedDeviceIds(), isEmpty);
  });
}
