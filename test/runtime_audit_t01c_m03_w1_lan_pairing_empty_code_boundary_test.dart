import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blank LAN pairing code is sent empty and rejected without local pairing',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedIdentityBefore =
        LocalDatabaseService.getString('app_identity_v1');
    final settingsBefore = LanSyncSettings.load().toJson();
    final requests = <Map<String, Object?>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, Object?>,
      );
      request.response.statusCode = HttpStatus.unauthorized;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode(<String, Object?>{
          'ok': false,
          'error': 'Invalid or expired LAN pairing code.',
        }),
      );
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: '  \t  ',
    );

    expect(result.ok, isFalse);
    expect(result.message, contains('expired or already used'));
    expect(requests, hasLength(1));
    expect(requests.single['code'], isEmpty);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(
      LocalDatabaseService.getString('app_identity_v1'),
      persistedIdentityBefore,
    );
    expect(LanSyncSettings.load().toJson(), settingsBefore);
  });
}
