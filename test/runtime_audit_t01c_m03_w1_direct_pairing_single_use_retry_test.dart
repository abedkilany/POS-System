import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'same used Direct code is rejected after post-claim rollback',
    (tester) async {
      final directory =
          Directory.systemTemp.createTempSync('m03-direct-rollback-reopen-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/store.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      final identityBefore = fixture.store.runtime.identity.toJson();
      final persistedIdentityBefore =
          LocalDatabaseService.getString('app_identity_v1');
      final persistedDirectSettingsBefore = LocalDatabaseService.getString(
        DirectSyncSettings.storageKey,
      );
      final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
        kind: 'full_store',
      );
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var manifestCount = 0;
      var claimCount = 0;
      final claimStatuses = <int>[];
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
              if (manifestCount == 1) {
                response.addAll(<String, Object?>{
                  'jobId': 'm03-w1-provisional-pair-job',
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
              } else {
                response['ok'] = false;
                response['error'] = 'injected post-claim snapshot failure';
              }
            } else if (requestKind == 'direct_snapshot_chunk') {
              final ordinal = (packet['ordinal'] as num).toInt();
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
          await utf8.decoder.bind(request).join();
          request.response.headers.contentType = ContentType.json;
          claimCount += 1;
          if (claimCount > 1) {
            request.response.statusCode = HttpStatus.conflict;
            claimStatuses.add(request.response.statusCode);
            request.response.write(
                '{"ok":false,"error":"Pairing code expired or already used."}');
            await request.response.close();
            return;
          }
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': fixture.store.runtime.identity.storeId,
            'branchId': fixture.store.runtime.identity.branchId,
            'hostDeviceId': 'm03-w1-provisional-pair-host',
            'deviceToken': 'm03-w1-provisional-pair-token',
            'transport': 'direct',
          }));
          claimStatuses.add(request.response.statusCode);
        } else if (request.uri.path == '/api/sync/realtime-ticket') {
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"m03-w1-provisional-ticket"}');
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
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: apiUrl,
      ).save();
      await DirectSyncSettings(
        apiBaseUrl: apiUrl,
        peerDeviceId: '',
        setupComplete: false,
        stunServer: 'stun:prior-settings.example:3478',
      ).save();
      m03UseWideView(tester);
      await tester.pumpWidget(
        m03App(SyncSetupPage(
          store: fixture.store,
          onDone: () async {},
        )),
      );
      await tester.pump();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SyncSetupPage)),
      );
      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('direct_pairing_code'),
        ),
        'M03-PROVISIONAL-DIRECT-01',
      );
      await tester.tap(find.text(tr.text('connect_to_store')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 5)),
      );
      await tester.pump();

      expect(manifestCount, greaterThanOrEqualTo(2));
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        persistedIdentityBefore,
      );
      final directSettings = DirectSyncSettings.load();
      expect(directSettings.peerDeviceId, isEmpty);
      expect(directSettings.setupComplete, isFalse);
      expect(
        directSettings.stunServer,
        'stun:prior-settings.example:3478',
      );
      expect(
        LocalDatabaseService.getString(DirectSyncSettings.storageKey),
        persistedDirectSettingsBefore,
      );

      final manifestsAfterRollback = manifestCount;
      final retryButton = find.text(tr.text('connect_to_store'));
      await tester.ensureVisible(retryButton);
      await tester.tap(retryButton);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 5)),
      );
      await tester.pump();

      expect(claimCount, 2);
      expect(claimStatuses, <int>[HttpStatus.ok, HttpStatus.conflict]);
      expect(manifestCount, manifestsAfterRollback);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        persistedIdentityBefore,
      );
      final afterRejectedRetry = DirectSyncSettings.load();
      expect(afterRejectedRetry.peerDeviceId, isEmpty);
      expect(afterRejectedRetry.setupComplete, isFalse);
      expect(
        LocalDatabaseService.getString(DirectSyncSettings.storageKey),
        persistedDirectSettingsBefore,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        persistedIdentityBefore,
      );
      final reopenedDirectSettings = DirectSyncSettings.load();
      expect(reopenedDirectSettings.peerDeviceId, isEmpty);
      expect(reopenedDirectSettings.setupComplete, isFalse);
      expect(
        reopenedDirectSettings.stunServer,
        'stun:prior-settings.example:3478',
      );
      expect(
        LocalDatabaseService.getString(DirectSyncSettings.storageKey),
        persistedDirectSettingsBefore,
      );
    },
  );
}
