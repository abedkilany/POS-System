import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying a denied Direct recovery claim has no local side effects',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-recovery-retry-token"}',
    );
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
    final requests = <http.Request>[];
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('recovery claim expired', 409);
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: false,
      apiBaseUrl: 'https://control.example.test',
    );

    final first = await service.recoverExistingStoreFromDirect(
      settings,
      storeId: 'ST-RETRY',
      branchId: 'BR-RETRY',
      recoveryKey: 'expired-recovery-key',
    );
    final second = await service.recoverExistingStoreFromDirect(
      settings,
      storeId: 'ST-RETRY',
      branchId: 'BR-RETRY',
      recoveryKey: 'expired-recovery-key',
    );

    expect(requests, hasLength(2));
    expect(requests[0].method, 'POST');
    expect(requests[1].method, requests[0].method);
    expect(requests[0].url, requests[1].url);
    expect(jsonDecode(requests[0].body), jsonDecode(requests[1].body));
    expect(first.ok, isFalse);
    expect(second.ok, isFalse);
    expect(first.message, second.message);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
  });
}
