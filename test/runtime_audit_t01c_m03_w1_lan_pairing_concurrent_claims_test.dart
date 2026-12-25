import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping rejected LAN claims preserve the client preimage', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedIdentityBefore =
        LocalDatabaseService.getString('app_identity_v1');
    final settingsBefore = LanSyncSettings.load().toJson();
    final receivedBodies = <Map<String, dynamic>>[];
    final pendingRequests = <HttpRequest>[];
    final bothRequestsArrived = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      receivedBodies.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>,
      );
      pendingRequests.add(request);
      if (pendingRequests.length == 2 && !bothRequestsArrived.isCompleted) {
        bothRequestsArrived.complete();
      }
    });

    final service = LanSyncService(fixture.store);
    final first = service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: 'M03-W1-OVERLAP-REJECTED',
    );
    final second = service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: 'M03-W1-OVERLAP-REJECTED',
    );
    await bothRequestsArrived.future;
    for (final request in pendingRequests) {
      request.response.statusCode = HttpStatus.unauthorized;
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"ok":false,"error":"invalid code"}');
      await request.response.close();
    }

    final results = await Future.wait(<Future<LanSyncResult>>[first, second]);

    expect(results.every((result) => !result.ok), isTrue);
    expect(receivedBodies, hasLength(2));
    expect(receivedBodies[0]['code'], 'M03-W1-OVERLAP-REJECTED');
    expect(receivedBodies[1]['code'], receivedBodies[0]['code']);
    expect(receivedBodies[1]['deviceId'], receivedBodies[0]['deviceId']);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(
      LocalDatabaseService.getString('app_identity_v1'),
      persistedIdentityBefore,
    );
    expect(LanSyncSettings.load().toJson(), settingsBefore);
  });
}
