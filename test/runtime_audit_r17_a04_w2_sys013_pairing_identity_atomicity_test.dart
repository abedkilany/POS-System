import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN pairing identity write failure preserves runtime and durable identity',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final before = fixture.store.runtime.identity.toJson();
    final persistedBefore = LocalDatabaseService.getString('app_identity_v1');
    await fixture.database.customStatement('''
      CREATE TRIGGER r17_a04_w2_fail_lan_pair_identity
      BEFORE INSERT ON settings
      WHEN NEW.key = 'app_identity_v1'
      BEGIN SELECT RAISE(ABORT, 'injected LAN pairing identity failure'); END;
    ''');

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
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'hostDeviceId': 'r17-w2-pair-host',
          'deviceId': fixture.store.runtime.identity.deviceId,
          'deviceToken': 'r17-w2-pair-token',
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: 'R17-W2-PAIR-CODE',
    );

    expect(result.ok, isFalse);
    expect(requests, <String>['/pairing/claim']);
    expect(fixture.store.runtime.identity.toJson(), before);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedBefore);
  });
}
