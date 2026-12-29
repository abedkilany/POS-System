import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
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
    'R17-A04-W3-06 AUX-069 imports a distinct Host snapshot and reads back its product',
    (tester) async {
      final host = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      const productId = 'r17-w3-aux069-host-snapshot-product';
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'Distinct Host snapshot product',
          code: 'R17-AUX069-HOST',
          price: 27,
          cost: 12,
          stock: 6,
          category: 'R17 Host snapshot',
        ),
      );
      final exported = await tester.runAsync(
        () => host.store.recovery.exportUnifiedSnapshotEnvelope(
          kind: 'full_store',
        ),
      );
      final snapshot = exported!;
      final hostDeviceId = host.store.runtime.identity.deviceId;
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      expect(chunks, isNotEmpty);
      await tester.runAsync(host.close);

      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final clientIdentityBefore = fixture.store.runtime.identity;
      expect(fixture.store.catalog.productById(productId), isNull);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var claimCount = 0;
      var manifestCount = 0;
      final servedOrdinals = <int>[];
      final claimBodies = <Map<String, dynamic>>[];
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
                'jobId': 'r17-w3-aux069-distinct-host-snapshot',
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
              servedOrdinals.add(ordinal);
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
          final body = jsonDecode(await request.transform(utf8.decoder).join())
              as Map<String, dynamic>;
          claimBodies.add(body);
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': clientIdentityBefore.storeId,
            'branchId': clientIdentityBefore.branchId,
            'hostDeviceId': hostDeviceId,
            'deviceId': clientIdentityBefore.deviceId,
            'deviceToken': 'r17-w3-aux069-client-token',
            'transport': 'direct',
          }));
        } else if (request.uri.path == '/api/sync/realtime-ticket') {
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"r17-w3-aux069-ticket"}');
        } else if (request.uri.path == '/api/sync/devices') {
          await request.transform(utf8.decoder).join();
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
      var doneCalls = 0;
      await tester.pumpWidget(
        m03App(
          SyncSetupPage(
            store: fixture.store,
            onDone: () async {
              doneCalls += 1;
            },
          ),
        ),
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
        'R17W3AUX069SNAPSHOT',
      );
      await tester.tap(find.text(tr.text('connect_to_store')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 5)),
      );
      await tester.pumpAndSettle();

      expect(claimCount, 1);
      expect(claimBodies, hasLength(1));
      expect(claimBodies.single['deviceId'], clientIdentityBefore.deviceId);
      expect(manifestCount, greaterThanOrEqualTo(1));
      expect(
        servedOrdinals.toSet(),
        <int>{for (var i = 0; i < chunks.length; i++) i},
      );
      expect(servedOrdinals.length, greaterThanOrEqualTo(chunks.length));
      expect(doneCalls, 1);
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(fixture.store.runtime.identity.deviceId, clientIdentityBefore.deviceId);
      expect(fixture.store.runtime.identity.deviceToken,
          'r17-w3-aux069-client-token');
      expect(fixture.store.runtime.identity.hostDeviceId, hostDeviceId);
      expect(fixture.store.runtime.identity.syncMode, SyncMode.directConnected);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized,
          'direct');
      expect(fixture.store.catalog.productById(productId)?.name,
          'Distinct Host snapshot product');

      final durableProduct = await tester.runAsync(() => fixture.database
          .customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(productId)],
          )
          .getSingle());
      expect(
        (jsonDecode(durableProduct!.read<String>('payload_json'))
            as Map<String, dynamic>)['name'],
        'Distinct Host snapshot product',
      );
      final persistedIdentity = jsonDecode(
        LocalDatabaseService.getString('app_identity_v1')!,
      ) as Map<String, dynamic>;
      expect(persistedIdentity['deviceId'], clientIdentityBefore.deviceId);
      expect(persistedIdentity['deviceRole'], DeviceRole.client.name);
      expect(persistedIdentity['deviceToken'], 'r17-w3-aux069-client-token');
      expect(DirectSyncSettings.load().peerDeviceId,
          hostDeviceId);
      expect(DirectSyncSettings.load().setupComplete, isTrue);
    },
  );
}
