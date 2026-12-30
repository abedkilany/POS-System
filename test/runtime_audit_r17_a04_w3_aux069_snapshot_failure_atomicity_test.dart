import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Map<String, dynamic> _stable(Map<String, dynamic> value) =>
    Map<String, dynamic>.of(value)..remove('updatedAt');

Future<Map<String, Object?>> _durableState(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final state = <String, Object?>{};
  for (final key in <String>[
    'app_identity_v1',
    DirectSyncSettings.storageKey,
    'host_authoritative_sync_device_state_v1',
    'direct_pairing_pending_bootstrap_v1',
  ]) {
    final row = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    state[key] = _stable(
      jsonDecode(row.read<String>('value')) as Map<String, dynamic>,
    );
  }
  for (final table in <String>[
    'sales',
    'sale_items',
    'products',
    'journal_entries',
    'journal_lines',
    'sync_events',
    'pending_sync_changes',
    'sync_queue',
  ]) {
    final rows = await fixture.database
        .customSelect('SELECT * FROM $table ORDER BY id')
        .get();
    state[table] = rows.map((row) => row.data).toList();
  }
  return state;
}

Future<void> _waitForPendingSnapshot(WidgetTester tester, Finder button) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    final rolledBack = SyncDiagnosticsLog.lines.value.any(
      (line) => line.contains(
        'snapshot remains pending; retry will reuse provisional claim',
      ),
    );
    if (rolledBack && tester.widget<FilledButton>(button).onPressed != null) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Late Direct snapshot failure did not retain the provisional claim');
}

Future<void> _waitForCompletion(
  WidgetTester tester,
  bool Function() completed,
) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (completed()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Pending Direct snapshot retry did not complete');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-NEXT-A04-AUX-069 late snapshot failure resumes one provisional claim',
    (tester) async {
      final host = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      const productId = 'r17-w3-aux069-failure-host-product';
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'First Host snapshot product',
          code: 'R17-AUX069-FAILURE',
          price: 31,
          cost: 14,
          stock: 5,
          category: 'R17 Host snapshot failure',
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
      await tester.runAsync(host.close);

      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final identityBefore = fixture.store.runtime.identity;
      const pairingCode = 'R17W3AUX069FAIL0001';
      final claims = <Map<String, dynamic>>[];
      final registeredDevices = <String, String>{};
      final relayRequests = <String>[];
      final servedOrdinals = <int>[];
      var manifestCount = 0;
      Map<String, dynamic>? firstImportedProduct;
      var completedConnections = 0;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/api/sync/realtime') {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.listen((raw) async {
            final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
            if (packet['type'] != 'relay_request') return;
            final requestId = packet['requestId']?.toString() ?? '';
            final requestKind = packet['requestKind']?.toString() ?? '';
            if (requestId.isEmpty) return;
            relayRequests.add(requestKind);
            final response = <String, Object?>{
              'type': 'relay_response',
              'requestId': requestId,
              'ok': true,
            };
            if (requestKind == 'direct_snapshot_manifest') {
              manifestCount += 1;
              if (manifestCount != 2) {
                response.addAll(<String, Object?>{
                  'jobId': 'r17-w3-aux069-first-successful-snapshot',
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
                final product = fixture.store.catalog.productById(productId);
                if (product != null) {
                  final row = await fixture.database.customSelect(
                    'SELECT payload_json FROM products WHERE id = ?',
                    variables: <Variable<Object>>[
                      Variable<String>(productId),
                    ],
                  ).getSingleOrNull();
                  firstImportedProduct = <String, dynamic>{
                    'memoryName': product.name,
                    'durablePayload': row == null
                        ? null
                        : jsonDecode(row.read<String>('payload_json')),
                  };
                }
                response['ok'] = false;
                response['error'] = 'injected later snapshot manifest failure';
              }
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
          final body = jsonDecode(await request.transform(utf8.decoder).join())
              as Map<String, dynamic>;
          claims.add(body);
          registeredDevices[
            '${body['storeId']}/${body['branchId']}/${body['deviceId']}'
          ] = 'r17-w3-aux069-provisional-token';
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': identityBefore.storeId,
            'branchId': identityBefore.branchId,
            'hostDeviceId': hostDeviceId,
            'deviceId': identityBefore.deviceId,
            'deviceToken': 'r17-w3-aux069-provisional-token',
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
      final previousDirectSettings = DirectSyncSettings(
        apiBaseUrl: apiUrl,
        peerDeviceId: '',
        setupComplete: false,
        autoSyncEnabled: false,
        stunServer: 'stun:r17-prior-settings.invalid:3478',
      );
      await previousDirectSettings.save();
      final durableBefore = (await tester.runAsync(
        () => _durableState(fixture),
      ))!;
      m03UseWideView(tester);
      await tester.pumpWidget(
        m03App(
          SyncSetupPage(
            store: fixture.store,
            onDone: () async {
              completedConnections += 1;
            },
          ),
        ),
      );
      await tester.pump();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SyncSetupPage)),
      );
      final codeField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('direct_pairing_code'),
      );
      final button = find.widgetWithText(
        FilledButton,
        tr.text('connect_to_store'),
      );
      await tester.enterText(codeField, pairingCode);
      await tester.tap(button);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 5)),
      );
      await _waitForPendingSnapshot(tester, button);

      expect(manifestCount, greaterThanOrEqualTo(2));
      expect(relayRequests, containsAll(<String>[
        'direct_snapshot_manifest',
        'direct_snapshot_chunk',
      ]));
      expect(
        servedOrdinals.toSet(),
        <int>{for (var i = 0; i < chunks.length; i++) i},
      );
      expect(firstImportedProduct, isNotNull);
      expect(firstImportedProduct!['memoryName'], 'First Host snapshot product');
      expect(
        (firstImportedProduct!['durablePayload'] as Map<String, dynamic>)['name'],
        'First Host snapshot product',
      );
      expect(claims, hasLength(1));
      expect(registeredDevices, hasLength(1));
      expect(fixture.store.runtime.identity.isClient, isTrue);
      expect(fixture.store.runtime.identity.deviceToken,
          'r17-w3-aux069-provisional-token');
      expect(fixture.store.runtime.identity.storeId, identityBefore.storeId);
      expect(fixture.store.runtime.identity.branchId, identityBefore.branchId);
      expect(fixture.store.runtime.identity.hostDeviceId, hostDeviceId);
      expect(DirectSyncSettings.load().setupComplete, isFalse);
      expect(DirectSyncSettings.load().peerDeviceId, hostDeviceId);
      expect(
        DirectSyncSettings.load().apiBaseUrl,
        previousDirectSettings.apiBaseUrl,
      );
      final pendingScope = jsonDecode(
        LocalDatabaseService.getString('direct_pairing_pending_bootstrap_v1')!,
      ) as Map<String, dynamic>;
      expect(pendingScope['apiBaseUrl'], previousDirectSettings.apiBaseUrl);
      expect(pendingScope['storeId'], fixture.store.runtime.identity.storeId);
      expect(pendingScope['branchId'], fixture.store.runtime.identity.branchId);
      expect(pendingScope['peerDeviceId'], hostDeviceId);
      expect(pendingScope['deviceId'], fixture.store.runtime.identity.deviceId);
      expect(pendingScope['hostDeviceId'], hostDeviceId);
      final durableAfterFailure = await tester.runAsync(
        () => _durableState(fixture),
      );
      expect(durableAfterFailure?['app_identity_v1'], isNot(durableBefore['app_identity_v1']));
      expect(durableAfterFailure?[DirectSyncSettings.storageKey],
          isNot(durableBefore[DirectSyncSettings.storageKey]));
      final importedProduct = await tester.runAsync(() => fixture.database
          .customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[
              Variable<String>(productId),
            ],
          )
          .getSingle());
      expect(
        (jsonDecode(importedProduct!.read<String>('payload_json'))
            as Map<String, dynamic>)['name'],
        'First Host snapshot product',
      );
      expect(registeredDevices, hasLength(1),
          reason: 'the resumed bootstrap must reuse the one remote claim');

      // The partially applied Host snapshot and provisional identity are a
      // recoverable generation. A retry resumes it without claiming again.
      await tester.tap(button);
      await tester.pump();
      await _waitForCompletion(tester, () => completedConnections == 1);
      expect(claims, hasLength(1));
      expect(registeredDevices, hasLength(1));
      expect(manifestCount, greaterThanOrEqualTo(3));
      expect(completedConnections, 1);
      expect(DirectSyncSettings.load().setupComplete, isTrue);
      expect(
        LocalDatabaseService.getString('direct_pairing_pending_bootstrap_v1'),
        isNull,
      );
      expect(fixture.store.runtime.identity.hostDeviceId, hostDeviceId);
      expect(
        fixture.store.catalog.productById(productId)?.name,
        'First Host snapshot product',
      );
    },
  );
}
