import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Sync Setup completes a successful Direct pairing and snapshot',
      (tester) async {
    final hostFixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      ),
    ))!;
    addTearDown(hostFixture.close);
    await hostFixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-direct-setup-host-product',
        code: 'M03-DIRECT-SETUP-HOST-PRODUCT',
        name: 'Host snapshot product',
        price: 27,
        cost: 9,
        stock: 4,
        category: 'M03 Direct snapshot',
      ),
    );
    final hostIdentity = hostFixture.store.runtime.identity;
    final snapshot =
        await hostFixture.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    await hostFixture.close();
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.localOnly,
      ),
    ))!;
    final identityBefore = fixture.store.runtime.identity;
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final claimedDeviceToken = 'm03-w1-direct-setup-client-token';
    var claimCount = 0;
    var manifestCount = 0;
    var chunkCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/realtime') {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((raw) {
          final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
          if (packet['type'] != 'relay_request') return;
          final requestId = packet['requestId']?.toString() ?? '';
          final requestKind = packet['requestKind']?.toString() ?? '';
          if (requestId.isEmpty) return;
          final response = <String, Object?>{
            'type': 'relay_response',
            'requestId': requestId,
            'ok': true,
          };
          if (requestKind == 'direct_snapshot_manifest') {
            manifestCount += 1;
            response.addAll(<String, Object?>{
              'jobId': 'm03-w1-direct-setup-snapshot',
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
            });
          } else if (requestKind == 'direct_snapshot_chunk') {
            final ordinal = (packet['ordinal'] as num).toInt();
            chunkCount += 1;
            response.addAll(<String, Object?>{
              'chunk': chunks[ordinal],
              'ordinal': ordinal,
              'totalChunks': chunks.length,
            });
          }
          socket.add(jsonEncode(response));
        });
        return;
      }
      if (request.uri.path == '/api/sync/pairing/claim') {
        claimCount += 1;
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': hostIdentity.storeId,
          'branchId': hostIdentity.branchId,
          'hostDeviceId': 'm03-w1-direct-setup-host',
          'deviceToken': claimedDeviceToken,
          'transport': 'direct',
        }));
      } else if (request.uri.path == '/api/sync/realtime-ticket') {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ticket":"m03-w1-direct-setup-ticket"}');
      } else if (request.uri.path == '/api/sync/devices') {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ok":true}');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final apiUrl = 'http://127.0.0.1:${server.port}';
    await VpsControlPlaneSettings(enabled: true, apiBaseUrl: apiUrl).save();
    await DirectSyncSettings(
      apiBaseUrl: apiUrl,
      peerDeviceId: '',
      setupComplete: false,
    ).save();
    m03UseWideView(tester);
    await tester.pumpWidget(
      m03App(SyncSetupPage(store: fixture.store, onDone: () async {})),
    );
    await tester.pump();
    final tr = AppLocalizations.of(tester.element(find.byType(SyncSetupPage)));
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('direct_pairing_code'),
      ),
      'M03-W1-DIRECT-SETUP-OK',
    );
    await tester.tap(find.text(tr.text('connect_to_store')));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(claimCount, 1);
    expect(manifestCount, greaterThanOrEqualTo(1));
    expect(chunkCount, greaterThanOrEqualTo(chunks.length));
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.deviceToken, claimedDeviceToken);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.directConnected);
    expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');
    expect(
      fixture.store.catalog.productById('m03-w1-direct-setup-host-product')?.name,
      'Host snapshot product',
    );
    final persistedIdentity = jsonDecode(
      LocalDatabaseService.getString('app_identity_v1')!,
    ) as Map<String, dynamic>;
    expect(persistedIdentity['deviceToken'], claimedDeviceToken);
    expect(DirectSyncSettings.load().peerDeviceId, 'm03-w1-direct-setup-host');
    expect(DirectSyncSettings.load().setupComplete, isTrue);
  });
}
