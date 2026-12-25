import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN claim for another Store is rejected before local pairing',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
    final requests = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      requests.add(request.uri.path);
      if (request.uri.path == '/pairing/claim') {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object>{
          'ok': true,
          'storeId': 'ST-FOREIGN01',
          'branchId': 'BR-FOREIGN01',
          'hostDeviceId': fixture.store.runtime.identity.hostDeviceId,
          'deviceId': fixture.store.runtime.identity.deviceId,
          'deviceToken': 'foreign-store-token',
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: 'M03-W1-FOREIGN-STORE',
    );

    expect(result.ok, isFalse);
    expect(requests, <String>['/pairing/claim']);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
  });
}
