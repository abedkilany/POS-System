import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping denied Direct recovery claims leave local identity unchanged',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-concurrent-recovery-token"}',
    );
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
    final requests = <http.Request>[];
    final bothRequestsEntered = Completer<void>();
    final releaseResponses = Completer<void>();
    final service = DirectControlPlaneService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        if (requests.length == 2 && !bothRequestsEntered.isCompleted) {
          bothRequestsEntered.complete();
        }
        await releaseResponses.future;
        return http.Response('recovery denied', 403);
      }),
    );
    const settings = VpsControlPlaneSettings(
      enabled: false,
      apiBaseUrl: 'https://control.example.test',
    );

    final first = service.recoverExistingStoreFromDirect(
      settings,
      storeId: 'ST-FIRST',
      branchId: 'BR-FIRST',
    );
    final second = service.recoverExistingStoreFromDirect(
      settings,
      storeId: 'ST-SECOND',
      branchId: 'BR-SECOND',
    );
    await bothRequestsEntered.future;
    releaseResponses.complete();
    final results = await Future.wait(<Future<DirectStoreRecoveryResult>>[
      first,
      second,
    ]);

    expect(requests, hasLength(2));
    expect(results.every((result) => !result.ok), isTrue);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
  });
}
