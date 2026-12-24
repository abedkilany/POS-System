import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN Host revocation triggers an isolated client reset and ACK',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final before = fixture.store.runtime.identity;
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
      token: 'm03-lan-token',
    );
    final ack = await acknowledgement.future;

    expect(result.ok, isFalse);
    expect(result.message, 'Device deleted by Host. Local data was wiped.');
    expect(ack, <String, dynamic>{
      'storeId': before.storeId,
      'branchId': before.branchId,
      'deviceId': before.deviceId,
      'deviceToken': before.deviceToken,
    });
    expect(fixture.store.recovery.hasLocalStoreData, isFalse);
    expect(fixture.store.runtime.identity.deviceId, isNot(before.deviceId));
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
  });

  test('malformed LAN access response does not reset the client', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final before = fixture.store.runtime.identity;
    var acknowledgementSeen = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        request.response.statusCode = HttpStatus.forbidden;
        request.response.write('not-json');
      } else if (request.uri.path == '/device-wipe-ack') {
        acknowledgementSeen = true;
        request.response.statusCode = HttpStatus.ok;
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).pullChangesOnly(
      '127.0.0.1',
      port: server.port,
      token: 'm03-lan-token',
    );

    expect(result.ok, isFalse);
    expect(acknowledgementSeen, isFalse);
    expect(fixture.store.runtime.identity.deviceId, before.deviceId);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.lanOnly);
    expect(fixture.store.recovery.hasLocalStoreData, isTrue);
  });
}
