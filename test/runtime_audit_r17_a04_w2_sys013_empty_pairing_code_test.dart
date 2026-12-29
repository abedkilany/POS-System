import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blank LAN pairing code is rejected before network or local changes',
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
    var requests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      requests++;
      request.response.statusCode = HttpStatus.ok;
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: '  \t  ',
    );

    expect(result.ok, isFalse);
    expect(result.message, 'Enter a LAN pairing code.');
    expect(requests, 0);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(
      LocalDatabaseService.getString('app_identity_v1'),
      persistedIdentityBefore,
    );
    expect(LanSyncSettings.load().toJson(), settingsBefore);
  });
}
