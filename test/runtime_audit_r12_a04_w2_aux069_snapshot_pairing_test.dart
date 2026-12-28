import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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

  testWidgets(
    'R12 AUX-069 imports a distinct Host snapshot and excludes overlapping post-claim Connect',
    (tester) async {
      final host = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      final hostIdentity = host.store.runtime.identity;
      const hostProductId = 'r12-a04-w2-host-snapshot-product';
      await tester.runAsync(() => host.store.catalog.addOrUpdateProduct(
            Product(
              id: hostProductId,
              name: 'R12 Host snapshot marker',
              code: 'R12-A04-W2-HOST',
              price: 47,
              cost: 19,
              stock: 6,
              category: 'R12 Host snapshot',
              storeId: hostIdentity.storeId,
              branchId: hostIdentity.branchId,
            ),
          ));
      final hostSnapshot = await tester.runAsync(() =>
          host.store.recovery.exportUnifiedSnapshotEnvelope(kind: 'full_store'));
      expect(hostSnapshot, isNotNull);
      final snapshot = hostSnapshot!;
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      await tester.runAsync(host.close);

      final client = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      final initialClientIdentity = client.store.runtime.identity;
      final manifestRequested = Completer<void>();
      final releaseManifest = Completer<void>();
      final expectedChunksRelayed = Completer<void>();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final claimedDeviceToken = 'r12-a04-w2-direct-client-token';
      var claimCount = 0;
      var manifestCount = 0;
      var chunkCount = 0;
      final relayedChunkOrdinals = <int>{};
      server.listen((request) async {
        if (request.uri.path == '/api/sync/realtime') {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.listen((raw) async {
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
              if (!manifestRequested.isCompleted) manifestRequested.complete();
              await releaseManifest.future;
              response.addAll(<String, Object?>{
                'jobId': 'r12-a04-w2-host-snapshot',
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
              relayedChunkOrdinals.add(ordinal);
              response.addAll(<String, Object?>{
                'chunk': chunks[ordinal],
                'ordinal': ordinal,
                'totalChunks': chunks.length,
              });
            }
            socket.add(jsonEncode(response));
            if (requestKind == 'direct_snapshot_chunk' &&
                relayedChunkOrdinals.length >= chunks.length &&
                !expectedChunksRelayed.isCompleted) {
              expectedChunksRelayed.complete();
            }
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
            'hostDeviceId': hostIdentity.deviceId,
            'deviceToken': claimedDeviceToken,
            'transport': 'direct',
          }));
        } else if (request.uri.path == '/api/sync/realtime-ticket') {
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"r12-a04-w2-ticket"}');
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
        m03App(SyncSetupPage(store: client.store, onDone: () async {})),
      );
      await tester.pump();
      final tr = AppLocalizations.of(tester.element(find.byType(SyncSetupPage)));
      final connect = find.widgetWithText(
        FilledButton,
        tr.text('connect_to_store'),
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('direct_pairing_code'),
        ),
        'R12-A04-W2-DIRECT-CLAIM',
      );
      await tester.tap(connect);
      await tester.pump();
      await tester.runAsync(() => manifestRequested.future);
      await tester.pump();

      expect(claimCount, 1);
      expect(manifestCount, 1);
      expect(tester.widget<FilledButton>(connect).onPressed, isNull);
      await tester.tap(connect);
      await tester.pump();
      expect(claimCount, 1);
      expect(manifestCount, 1);

      releaseManifest.complete();
      await tester.runAsync(() => expectedChunksRelayed.future);
      await tester.pumpAndSettle();

      expect(claimCount, 1);
      expect(manifestCount, greaterThanOrEqualTo(1));
      expect(chunkCount, greaterThanOrEqualTo(chunks.length));
      expect(client.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(client.store.runtime.identity.deviceToken, claimedDeviceToken);
      expect(client.store.runtime.identity.syncMode, SyncMode.directConnected);
      expect(
        client.store.runtime.identity.activeSyncTransportNormalized,
        'direct',
      );
      final persistedIdentity = jsonDecode(
        LocalDatabaseService.getString('app_identity_v1')!,
      ) as Map<String, dynamic>;
      expect(persistedIdentity['deviceToken'], claimedDeviceToken);
      expect(DirectSyncSettings.load().peerDeviceId, hostIdentity.deviceId);
      expect(DirectSyncSettings.load().setupComplete, isTrue);
      expect(client.store.catalog.productById(hostProductId)?.name,
          'R12 Host snapshot marker');
      expect(client.store.catalog.productById(hostProductId)?.stock, 6);
      expect(initialClientIdentity.deviceId, isNot(hostIdentity.deviceId));
    },
  );
}
