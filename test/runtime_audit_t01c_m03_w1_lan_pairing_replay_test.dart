import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying a consumed LAN pairing code does not change the claimed client',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    const pairingCode = 'M03-REPLAY-PAIR-17';
    const deviceToken = 'm03-replay-client-token-17';
    final initialIdentity = fixture.store.runtime.identity;
    final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    var claimCount = 0;
    final requests = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      requests.add(request.uri.path);
      if (request.uri.path == '/pairing/claim') {
        claimCount += 1;
        if (claimCount == 1) {
          await utf8.decoder.bind(request).join();
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': initialIdentity.storeId,
            'branchId': initialIdentity.branchId,
            'hostDeviceId': initialIdentity.hostDeviceId,
            'deviceId': initialIdentity.deviceId,
            'deviceToken': deviceToken,
          }));
        } else {
          request.response.statusCode = HttpStatus.forbidden;
          request.response.write('pairing code already used');
        }
      } else if (request.uri.path == '/snapshot/manifest') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'snapshotManifest': snapshot['snapshotManifest'],
          'totalChunks': snapshot['totalChunks'],
          'snapshotFormat': snapshot['snapshotFormat'],
          'snapshotVersion': snapshot['snapshotVersion'],
          'snapshotKind': snapshot['snapshotKind'],
          'syncGeneratedAt': snapshot['syncGeneratedAt'],
          'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
          'snapshotGeneration': snapshot['snapshotGeneration'],
          'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
          'restoreCommandId': snapshot['restoreCommandId'],
          'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
        }));
      } else if (request.uri.path == '/snapshot/chunk') {
        final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'chunk': chunks[ordinal],
          'ordinal': ordinal,
          'totalChunks': chunks.length,
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final service = LanSyncService(fixture.store);
    final first = await service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: pairingCode,
    );
    expect(first.ok, isTrue);
    final identityAfterClaim = fixture.store.runtime.identity.toJson();
    final persistedAfterClaim = LocalDatabaseService.getString('app_identity_v1');
    final settingsAfterClaim = LanSyncSettings.load().toJson();

    final replay = await service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: pairingCode,
    );

    expect(replay.ok, isFalse);
    expect(replay.message, contains('already used'));
    expect(claimCount, 2);
    expect(requests.where((path) => path == '/snapshot/manifest'), hasLength(1));
    expect(fixture.store.runtime.identity.toJson(), identityAfterClaim);
    expect(LocalDatabaseService.getString('app_identity_v1'), persistedAfterClaim);
    expect(LanSyncSettings.load().toJson(), settingsAfterClaim);
  });
}
