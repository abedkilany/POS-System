import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('remote Host revocation resets a restricted local client and ACKs its prior identity',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-revocation-view-only',
        fullName: 'M03 revocation view only',
        username: 'm03-revocation-view-only',
        passwordHash: '',
        roleId: 'm03-w1-revocation-view-only',
      ),
      currentRole: 'm03-w1-revocation-view-only',
      permissions: const <String>{AppPermission.settingsView, AppPermission.syncView},
      rememberLogin: false,
    );
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);

    final identityBefore = fixture.store.runtime.identity;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final acknowledgement = Completer<Map<String, dynamic>>();
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'wipeRequired': true,
          'action': 'wipe_local_data',
        }));
      } else if (request.uri.path == '/device-wipe-ack') {
        final body = await utf8.decoder.bind(request).join();
        acknowledgement.complete(jsonDecode(body) as Map<String, dynamic>);
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-w1-revocation-scoped-token',
    );
    final ack = await acknowledgement.future;

    expect(result.ok, isFalse);
    expect(result.message, 'Device deleted by Host. Local data was wiped.');
    expect(ack, <String, dynamic>{
      'storeId': identityBefore.storeId,
      'branchId': identityBefore.branchId,
      'deviceId': identityBefore.deviceId,
      'deviceToken': identityBefore.deviceToken,
    });
    expect(fixture.store.recovery.hasLocalStoreData, isFalse);
    expect(fixture.store.runtime.identity.deviceId, isNot(identityBefore.deviceId));
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
  });
}
