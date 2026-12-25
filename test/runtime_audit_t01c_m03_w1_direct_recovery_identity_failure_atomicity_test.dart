import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed recovery identity write leaves memory and SQLite divergent',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
    final identityBefore = fixture.store.runtime.identity.toJson();
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      jsonEncode(<String, Object>{
        'accountToken': 'm03-recovery-account-token',
        'directSyncEnabled': true,
      }),
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_recovery_identity
      BEFORE INSERT ON settings
      WHEN NEW.key = 'app_identity_v1'
      BEGIN SELECT RAISE(ABORT, 'injected recovered identity write failure'); END;
    ''');

    final requests = <http.Request>[];
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object>{
            'ok': true,
            'branchId': 'BR-RECOVERED',
            'deviceToken': 'recovered-device-token',
            'hostDeviceId': 'recovered-host-device',
            'controlPlaneTenantId': 'recovered-tenant',
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: false,
      apiBaseUrl: 'http://127.0.0.1:1',
    );

    final result = await service.recoverExistingStoreFromDirect(
      settings,
      storeId: 'ST-RECOVERED',
      branchId: 'BR-RECOVERED',
    );

    expect(result.ok, isFalse);
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/api/sync/recovery/claim');
    expect(fixture.store.runtime.identity.storeId, 'ST-RECOVERED');
    expect(fixture.store.runtime.identity.deviceToken, 'recovered-device-token');
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
    expect(identityBefore['storeId'], isNot('ST-RECOVERED'));
  });
}
