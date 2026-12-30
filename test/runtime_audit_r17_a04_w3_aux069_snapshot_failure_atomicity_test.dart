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

Future<void> _waitForRollback(WidgetTester tester, Finder button) async {
  for (var i = 0; i < 400; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    final rolledBack = SyncDiagnosticsLog.lines.value.any(
      (line) => line.contains(
        'provisional bootstrap rolled back after failed snapshot',
      ),
    );
    if (rolledBack && tester.widget<FilledButton>(button).onPressed != null) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Late Direct snapshot failure did not finish its rollback');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-07 AUX-069 late manifest failure rolls back durable provisional identity and settings',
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
      Map<String, dynamic>? pendingReceiptAtClaim;
      final relayRequests = <String>[];
      final servedOrdinals = <int>[];
      var manifestCount = 0;
      Map<String, dynamic>? firstImportedProduct;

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
              if (manifestCount == 1) {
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
          pendingReceiptAtClaim = jsonDecode(
            LocalDatabaseService.getString(
              'direct_pairing_pending_reconciliation_v1',
            ),
          ) as Map<String, dynamic>;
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
            onDone: () async {},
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
      await _waitForRollback(tester, button);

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
      expect(pendingReceiptAtClaim, isNotNull);
      expect(pendingReceiptAtClaim!['status'], 'claim_pending');
      expect(pendingReceiptAtClaim!.containsKey('code'), isFalse);
      expect(pendingReceiptAtClaim!['storeId'], identityBefore.storeId);
      expect(pendingReceiptAtClaim!['branchId'], identityBefore.branchId);
      expect(pendingReceiptAtClaim!['deviceId'], identityBefore.deviceId);
      expect(registeredDevices, hasLength(1));
      expect(_stable(fixture.store.runtime.identity.toJson()),
          _stable(identityBefore.toJson()));
      expect(DirectSyncSettings.load().toJson(), previousDirectSettings.toJson());
      final durableAfterFailure = await tester.runAsync(
        () => _durableState(fixture),
      );
      final identityAndSettingsKeys = <String>{
        'app_identity_v1',
        DirectSyncSettings.storageKey,
      };
      for (final key in identityAndSettingsKeys) {
        expect(durableAfterFailure?[key], durableBefore[key]);
      }
      final pendingReceipt = jsonDecode(
        LocalDatabaseService.getString(
          'direct_pairing_pending_reconciliation_v1',
        ),
      ) as Map<String, dynamic>;
      expect(
        pendingReceipt['status'],
        'remote_claim_confirmed_snapshot_pending',
      );
      expect(pendingReceipt['storeId'], identityBefore.storeId);
      expect(pendingReceipt['branchId'], identityBefore.branchId);
      expect(pendingReceipt['deviceId'], identityBefore.deviceId);
      expect(pendingReceipt.containsKey('code'), isFalse);
      expect(
        (pendingReceipt['codeFingerprint'] as String).contains(pairingCode),
        isFalse,
      );
      await tester.enterText(codeField, 'R17W3AUX069NEW0002');
      await tester.tap(button);
      await tester.pump();
      expect(
        claims,
        hasLength(1),
        reason: 'a new claim is blocked while the prior claim is pending',
      );
      await tester.enterText(codeField, pairingCode);
      await tester.tap(button);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 5)),
      );
      expect(
        claims,
        hasLength(2),
        reason: 'same-code retry reconciles the original claim intent',
      );
      expect(registeredDevices, hasLength(1));
      expect(registeredDevices.values.single,
          'r17-w3-aux069-provisional-token');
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
          reason: 'the successful remote claim has no compensation route');
      expect(registeredDevices.values.single,
          'r17-w3-aux069-provisional-token');
      expect(
        SyncDiagnosticsLog.lines.value.any(
          (line) => line.contains('remote claim pending reconciliation'),
        ),
        isTrue,
      );
    },
  );
}
