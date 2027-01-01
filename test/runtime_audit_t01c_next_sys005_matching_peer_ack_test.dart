import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

// The real Host exports the responses before switching the process-global
// database fixture to an independent Client. Only the wire is controlled.
class _RecoveryPeer implements SecurePeerSession {
  _RecoveryPeer(this.manifest, this.chunks, this.onAck);
  final Map<String, dynamic> manifest;
  final List<Map<String, dynamic>> chunks;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) onAck;
  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final kinds = <String>[];
  @override
  String get transportType => 'controlled-recovery-direct';
  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    expect(type, 'direct_request');
    final kind = payload['requestKind'] as String;
    kinds.add(kind);
    Map<String, dynamic> answer;
    if (kind == 'direct_client_snapshot_manifest') {
      answer = manifest;
    } else if (kind == 'direct_client_snapshot_chunk') {
      expect(payload['jobId'], manifest['jobId']);
      answer = chunks[payload['index'] as int];
    } else if (kind == 'direct_client_ack') {
      answer = await onAck(payload);
    } else {
      throw StateError('Unexpected request: $kind');
    }
    _messages.add({
      'type': 'direct_response', 'requestId': payload['requestId'],
      'ok': true, ...answer,
    });
  }
  @override
  Future<void> close() => _messages.close();
}

Future<String?> _scalar(M03Fixture fixture, String key) async {
  final row = await fixture.database.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingleOrNull();
  return row?.read<String>('value');
}

Future<String> _productName(M03Fixture fixture, String id) async {
  final row = await fixture.database.customSelect(
    'SELECT payload_json FROM products WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return (jsonDecode(row.read<String>('payload_json')) as Map)['name'] as String;
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('SYS-005 mounted Settings recovery did not settle');
}

Future<void> _enterBackupRestore(WidgetTester tester, M03Fixture fixture) async {
  await tester.pumpWidget(
    m03App(
      Scaffold(
        body: SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 250));
  final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
  final backupNav = find.text(tr.text('backup_restore')).first;
  await tester.ensureVisible(backupNav);
  await tester.tap(backupNav);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<Map<String, dynamic>> _readSettingsJson(
  M03Fixture fixture,
  String key,
) async {
  final rows = await fixture.database.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  expect(rows, hasLength(1));
  return jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-NEXT-SYS-005 recovered Host and independent Client persist matching snapshot ACK after reopen',
    (tester) => HttpOverrides.runWithHttpOverrides(() async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final directory = await Directory.systemTemp.createTemp('t01c-sys005-settings-');
      final databaseFile = File('${directory.path}/settings-recovery.sqlite');
      final secureValues = <String, String>{};
      final clientFile = File('${directory.path}/independent-client.sqlite');
      final clientSecrets = <String, String>{};
      final clientId = (await tester.runAsync(() async {
        final initialClient = await M03Fixture.open(file: clientFile,
            role: DeviceRole.client, secureStorageValues: clientSecrets);
        final id = initialClient.store.sync.deviceId;
        await initialClient.close();
        return id;
      }))!;
      late M03Fixture fixture;
      HttpServer? authority;
      final sockets = <WebSocket>[];
      addTearDown(() async {
        for (final socket in sockets) {
          await socket.close();
        }
        await authority?.close(force: true);
        await fixture.close();
        await directory.delete(recursive: true);
      });

      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile, secureStorageValues: secureValues),
      ))!;
      final store = fixture.store;
      final currentDeviceId = store.sync.deviceId;
      expect(currentDeviceId, isNot(clientId));
      final previousIdentity = store.runtime.identity;
      expect(previousIdentity.hostDeviceId, currentDeviceId);
      expect(store.security.hasPermission(AppPermission.syncManage), isTrue);
      expect(store.security.hasPermission(AppPermission.backupManage), isTrue);

      await tester.runAsync(() async {
        await AccountAuthCache.saveStrict(const AccountAuthCache(
          mode: 'login',
          accountId: 't01c-sys005-settings-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          username: 'owner',
          storeName: 'M03 isolated store',
          accountToken: 't01c-sys005-settings-account-token',
          refreshToken: 't01c-sys005-settings-refresh-token',
          directSyncEnabled: true,
        ));
      });

      final snapshotIdentity = previousIdentity.copyWith(
        hostDeviceId: currentDeviceId,
        deviceToken: 't01c-sys005-authority-device-token',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
      );
      await tester.runAsync(() => store.runtime.recoverExistingStoreIdentity(
            storeId: snapshotIdentity.storeId,
            branchId: snapshotIdentity.branchId,
            hostDeviceId: currentDeviceId,
            deviceToken: snapshotIdentity.deviceToken,
            deviceRole: DeviceRole.host,
            syncMode: SyncMode.directConnected,
          ));
      final snapshotProduct = Product(
        id: 'T01C-SYS005-SETTINGS-PRODUCT',
        name: 'Authority snapshot product',
        code: 'T01C-SYS005',
        price: 31,
        cost: 12,
        stock: 27,
        category: 'Settings recovery witness',
      );
      await tester.runAsync(() => store.catalog.addOrUpdateProduct(snapshotProduct));
      final chunks = await tester.runAsync(
        () => store.sync.exportSnapshotChunks(kind: 'full_store'),
      );
      expect(chunks, isNotEmpty);
      final snapshotChunks = chunks!;
      final manifest = Map<String, dynamic>.from(
        snapshotChunks.first['snapshotManifest'] as Map,
      );

      await tester.runAsync(() => store.runtime.recoverExistingStoreIdentity(
            storeId: previousIdentity.storeId,
            branchId: previousIdentity.branchId,
            hostDeviceId: previousIdentity.hostDeviceId,
            deviceToken: previousIdentity.deviceToken,
            controlPlaneTenantId: previousIdentity.controlPlaneTenantId,
            deviceRole: previousIdentity.deviceRole,
            syncMode: previousIdentity.syncMode,
          ));
      await tester.runAsync(() => store.catalog.addOrUpdateProduct(
            snapshotProduct.copyWith(name: 'Local pre-recovery product'),
          ));
      await tester.runAsync(LocalDatabaseService.flushPendingWrites);

      authority = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      final claimBodies = <Map<String, dynamic>>[];
      final relayKinds = <String>[];
      var ticketRequests = 0;
      var heartbeatRequests = 0;
      final snapshotGeneration = 't01c-sys005-settings-generation';
      authority!.listen((request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final socket = await WebSocketTransformer.upgrade(request);
          sockets.add(socket);
          socket.listen((raw) {
            final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
            final kind = (packet['requestKind'] ?? '').toString();
            if (kind.isEmpty) {
              relayKinds.add((packet['type'] ?? '').toString());
              return;
            }
            relayKinds.add(kind);
            final response = <String, Object?>{
              'type': 'relay_response',
              'requestId': packet['requestId'],
              'ok': true,
            };
            if (kind == 'direct_snapshot_manifest') {
              response.addAll(<String, Object?>{
                'jobId': snapshotChunks.first['jobId'],
                'snapshotManifest': manifest,
                'totalChunks': snapshotChunks.length,
                'snapshotFormat': snapshotChunks.first['snapshotFormat'],
                'snapshotVersion': snapshotChunks.first['snapshotVersion'],
                'snapshotKind': 'full_store',
                'syncGeneratedAt': snapshotChunks.first['generatedAt'],
                'syncGeneratedSequence': 1,
                'hostSnapshotGeneration': snapshotGeneration,
                'snapshotGeneration': snapshotGeneration,
              });
            } else if (kind == 'direct_snapshot_chunk') {
              final ordinal = (packet['ordinal'] as num).toInt();
              response.addAll(<String, Object?>{
                'ordinal': ordinal,
                'totalChunks': snapshotChunks.length,
                'chunk': snapshotChunks[ordinal],
              });
            }
            socket.add(jsonEncode(response));
          });
          return;
        }

        final body = request.method == 'POST'
            ? jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>
            : <String, dynamic>{};
        if (request.uri.path == '/api/sync/recovery/claim') {
          claimBodies.add(body);
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'branchId': 'BR-M03AUDIT',
            'hostDeviceId': currentDeviceId,
            'deviceToken': 't01c-sys005-authority-device-token',
            'username': 'owner',
            'storeName': 'M03 isolated store',
            'storeSlug': 'm03audit',
            'directSyncEnabled': true,
            'snapshotGeneration': snapshotGeneration,
          }));
        } else if (request.uri.path == '/api/sync/realtime-ticket') {
          ticketRequests++;
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"t01c-sys005-ticket"}');
        } else if (request.uri.path == '/api/sync/host-heartbeat') {
          heartbeatRequests++;
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ok":true}');
        } else {
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('{}');
        }
        await request.response.close();
      });
      await tester.runAsync(() => VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${authority!.port}',
          ).save());

      await _enterBackupRestore(tester, fixture);
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final recoverButton = find.text(tr.text('recover_store_data')).last;
      expect(recoverButton, findsOneWidget);
      await tester.ensureVisible(recoverButton);
      await tester.tap(recoverButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(tr.text('recover_store_data')).last, findsOneWidget);
      expect(find.text(tr.text('store_id_label') + ': ST-M03AUDIT'), findsOneWidget);
      final confirm = find.text(tr.text('recover')).last;
      await tester.tap(confirm);
      await _waitFor(
        tester,
        () => find.text('Current Store recovered successfully.').evaluate().isNotEmpty,
      );
      await tester.runAsync(LocalDatabaseService.flushPendingWrites);

      expect(claimBodies, hasLength(1));
      expect(claimBodies.single['storeId'], 'ST-M03AUDIT');
      expect(claimBodies.single['branchId'], 'BR-M03AUDIT');
      expect(claimBodies.single['deviceId'], currentDeviceId);
      expect(claimBodies.single['requestId'], isNotEmpty);
      expect(relayKinds, containsAll(<String>[
        'direct_snapshot_manifest',
        'direct_snapshot_chunk',
        'direct_snapshot_release',
      ]));
      expect(ticketRequests, greaterThanOrEqualTo(1));
      expect(heartbeatRequests, 1);

      final durableIdentity = await _readSettingsJson(fixture, 'app_identity_v1');
      final durableProductRows = await fixture.database.customSelect(
        'SELECT payload_json FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('T01C-SYS005-SETTINGS-PRODUCT'),
        ],
      ).get();
      expect(durableIdentity['storeId'], 'ST-M03AUDIT');
      expect(durableIdentity['branchId'], 'BR-M03AUDIT');
      expect(durableIdentity['hostDeviceId'], currentDeviceId);
      expect(durableIdentity['deviceToken'], 't01c-sys005-authority-device-token');
      expect(durableProductRows, hasLength(1));
      final durableProduct = jsonDecode(
        durableProductRows.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(durableProduct['name'], snapshotProduct.name);
      expect(store.catalog.productById(snapshotProduct.id)?.name, snapshotProduct.name);

      final hostIdentity = store.runtime.identity;
      final scope = (storeId: hostIdentity.storeId, branchId: hostIdentity.branchId,
          storeEpoch: hostIdentity.storeEpoch);
      final wire = (await tester.runAsync(() async {
        final endpoint = DirectHostSyncEndpoint(store,
            authenticatedDeviceId: clientId, authorization: scope);
        final manifest = await endpoint.handleRequest('direct_client_snapshot_manifest',
            {'deviceId': clientId});
        expect(manifest['snapshotAckContract'], 1);
        final responses = <Map<String, dynamic>>[];
        for (var index = 0; index < (manifest['totalChunks'] as int); index++) {
          responses.add(await endpoint.handleRequest('direct_client_snapshot_chunk', {
            'deviceId': clientId, 'jobId': manifest['jobId'], 'index': index,
          }));
        }
        final scopeKey = base64Url.encode(utf8.encode(jsonEncode([
          hostIdentity.storeId, hostIdentity.branchId, hostIdentity.storeEpoch,
          hostIdentity.deviceId, clientId,
        ])));
        final key = '${DirectHostSyncEndpoint.issuedSnapshotKeyPrefix}$scopeKey';
        final raw = await _scalar(fixture, key);
        expect(raw, isNotNull);
        final receipt = jsonDecode(raw!) as Map<String, dynamic>;
        expect(receipt['jobId'], manifest['jobId']);
        return (manifest: manifest, chunks: responses, key: key, receipt: receipt);
      }))!;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);

      // The independent Client must commit its product and pending ACK before
      // attempting ACK. Retain the marker across an unconfirmed response.
      final ack = (await tester.runAsync(() async {
        final client = await M03Fixture.open(file: clientFile, role: DeviceRole.client,
            pairedHostDeviceId: hostIdentity.deviceId,
            syncMode: SyncMode.directConnected, secureStorageValues: clientSecrets);
        expect(client.store.sync.deviceId, clientId);
        expect(client.store.runtime.identity.storeEpoch, hostIdentity.storeEpoch);
        Map<String, dynamic>? outbound;
        final peer = _RecoveryPeer(wire.manifest, wire.chunks, (packet) async {
          expect(await _productName(client, snapshotProduct.id), snapshotProduct.name);
          final marker = jsonDecode((await _scalar(client, 'direct_snapshot_pending_ack_v1'))!)
              as Map<String, dynamic>;
          expect(marker['jobId'], wire.receipt['jobId']);
          expect(marker['sequence'], wire.receipt['sequence']);
          expect(packet['snapshotJobId'], marker['jobId']);
          expect(packet['ackSequence'], marker['sequence']);
          outbound = Map<String, dynamic>.from(packet);
          return {'ok': false, 'error': 'controlled lost acknowledgement'};
        });
        final session = DirectPeerRequestSession(peer);
        try {
          final first = await DirectClientSyncService(client.store, session)
              .rebuildFromHostSnapshot();
          expect(first.ok, isFalse);
          expect(outbound, isNotNull);
          expect(peer.kinds.last, 'direct_client_ack');
          return outbound!;
        } finally {
          await session.close();
          await client.close();
        }
      }))!;

      await tester.runAsync(() async {
        final reopened = await M03Fixture.open(file: clientFile,
            role: DeviceRole.client, preserveExistingIdentity: true,
            secureStorageValues: clientSecrets);
        try {
          expect(await _productName(reopened, snapshotProduct.id), snapshotProduct.name);
          final marker = jsonDecode((await _scalar(reopened, 'direct_snapshot_pending_ack_v1'))!)
              as Map<String, dynamic>;
          expect(marker['jobId'], wire.receipt['jobId']);
          expect(marker['sequence'], wire.receipt['sequence']);
        } finally {
          await reopened.close();
        }
      });

      final confirmation = (await tester.runAsync(() async {
        final reopenedHost = await M03Fixture.open(file: databaseFile,
            preserveExistingIdentity: true, secureStorageValues: secureValues);
        try {
          expect(await _productName(reopenedHost, snapshotProduct.id), snapshotProduct.name);
          expect(jsonDecode((await _scalar(reopenedHost, wire.key))!), wire.receipt);
          final endpoint = DirectHostSyncEndpoint(reopenedHost.store,
              authenticatedDeviceId: clientId, authorization: scope);
          final before = SyncDeviceStateStore.loadPeerStates().map((s) => s.toJson()).toList();
          final wrongPeer = throwsA(isA<StateError>().having(
              (error) => error.message, 'message', contains('authenticated peer scope')));
          // An authenticated client cannot acknowledge on another client's
          // behalf, even by omitting the snapshot job or using push/pull routes.
          final genericAck = {
            'deviceId': 'other-client',
            'appliedSequence': ack['appliedSequence'],
            'ackSequence': ack['ackSequence'],
            'appliedCursor': ack['appliedCursor'],
            'ackCursor': ack['ackCursor'],
          };
          for (final kind in [
            'direct_client_ack', 'direct_client_push', 'direct_client_pull',
            'direct_client_pull_chunk', 'direct_client_snapshot_manifest',
            'direct_client_snapshot_chunk',
          ]) {
            await expectLater(endpoint.handleRequest(kind, {
              ...genericAck, 'changes': const <dynamic>[],
              'sinceSequence': 0, 'pullId': 'missing', 'chunkIndex': 0,
              'index': 0, 'jobId': 'missing',
            }), wrongPeer);
          }
          final staleEpoch = DirectHostSyncEndpoint(reopenedHost.store,
              authenticatedDeviceId: clientId, authorization: (
                storeId: scope.storeId, branchId: scope.branchId,
                storeEpoch: scope.storeEpoch + 1,
              ));
          await expectLater(staleEpoch.handleRequest('direct_client_ack', {
            ...genericAck, 'deviceId': clientId,
          }), wrongPeer);
          expect(SyncDeviceStateStore.loadPeerStates().map((s) => s.toJson()).toList(), before);
          // A legitimate pull can request a snapshot without carrying a job ID.
          final validPull = await endpoint.handleRequest('direct_client_pull',
              {'deviceId': clientId, 'sinceSequence': 0});
          expect(validPull['needsSnapshot'], isTrue);
          await expectLater(endpoint.handleRequest('direct_client_ack',
              {...ack, 'snapshotJobId': 'wrong-generation'}), throwsStateError);
          await expectLater(endpoint.handleRequest('direct_client_ack',
              {...ack, 'deviceId': 'other-client'}), throwsStateError);
          await expectLater(endpoint.handleRequest('direct_client_ack',
              {...ack, 'ackSequence': (ack['ackSequence'] as int) + 1}), throwsStateError);
          expect(SyncDeviceStateStore.loadPeerStates().map((s) => s.toJson()).toList(), before);
          await expectLater(endpoint.handleRequest('direct_client_ack',
              {...ack, 'ackCursor': '1999-01-01T00:00:00Z'}), throwsStateError);
          final legacy = DirectHostSyncEndpoint(reopenedHost.store,
              authenticatedDeviceId: 'pre-upgrade-client', authorization: scope);
          final reissue = await legacy.handleRequest('direct_client_ack',
              {...ack, 'deviceId': 'pre-upgrade-client'});
          expect(reissue['snapshotReissueRequired'], isTrue);
          expect(SyncDeviceStateStore.loadPeerStates().map((s) => s.toJson()).toList(), before);
          final accepted = await endpoint.handleRequest('direct_client_ack', ack);
          expect(accepted['snapshotJobId'], wire.receipt['jobId']);
          expect(accepted['ackSequence'], wire.receipt['sequence']);
          final persisted = SyncDeviceStateStore.loadPeerStates()
              .singleWhere((s) => s.deviceId == clientId);
          expect(persisted.lastAckSequence, wire.receipt['sequence']);
          expect(persisted.lastAckCursor!.isAtSameMomentAs(
              DateTime.parse(wire.receipt['cursor'] as String)), isTrue);
          return accepted;
        } finally {
          await reopenedHost.close();
        }
      }))!;

      await tester.runAsync(() async {
        final reopenedClient = await M03Fixture.open(file: clientFile,
            role: DeviceRole.client, preserveExistingIdentity: true,
            secureStorageValues: clientSecrets);
        final peer = _RecoveryPeer(wire.manifest, wire.chunks, (packet) async {
          expect(await _productName(reopenedClient, snapshotProduct.id), snapshotProduct.name);
          expect(packet['snapshotJobId'], ack['snapshotJobId']);
          expect(packet['ackSequence'], ack['ackSequence']);
          return confirmation;
        });
        final session = DirectPeerRequestSession(peer);
        try {
          expect((await DirectClientSyncService(reopenedClient.store, session)
              .rebuildFromHostSnapshot()).ok, isTrue);
          expect(peer.kinds, ['direct_client_ack']);
          expect(await _scalar(reopenedClient, 'direct_snapshot_pending_ack_v1'), '');
          expect(await _productName(reopenedClient, snapshotProduct.id), snapshotProduct.name);
        } finally {
          await session.close();
          await reopenedClient.close();
        }
      });
      await tester.runAsync(() async {
        final finalHost = await M03Fixture.open(file: databaseFile,
            preserveExistingIdentity: true, secureStorageValues: secureValues);
        try {
          final state = SyncDeviceStateStore.loadPeerStates()
              .singleWhere((s) => s.deviceId == clientId);
          expect(state.lastAckSequence, wire.receipt['sequence']);
          final physicalStates = jsonDecode((await _scalar(finalHost,
              'host_authoritative_sync_peer_states_v1'))!) as List;
          final physicalState = physicalStates.cast<Map>().singleWhere(
              (row) => row['deviceId'] == clientId);
          expect(physicalState['lastAckSequence'], wire.receipt['sequence']);
          expect(state.lastAckCursor!.isAtSameMomentAs(
              DateTime.parse(wire.receipt['cursor'] as String)), isTrue);
          expect(await _productName(finalHost, snapshotProduct.id), snapshotProduct.name);
        } finally {
          await finalHost.close();
        }
      });
    }, _LoopbackHttpOverrides()),
  );

  test('authenticated Direct ACK requires a complete issued pull and push origin binding',
      () async {
    final fixture = await M03Fixture.open();
    final store = fixture.store;
    final identity = store.runtime.identity;
    const peerId = 'direct-matching-peer';
    const peerStatesKey = 'host_authoritative_sync_peer_states_v1';
    final scope = (storeId: identity.storeId, branchId: identity.branchId,
        storeEpoch: identity.storeEpoch);
    final endpoint = DirectHostSyncEndpoint(store,
        authenticatedDeviceId: peerId, authorization: scope);
    Map<String, dynamic> ack(int sequence, String cursor) => {
      'deviceId': peerId, 'appliedSequence': sequence, 'ackSequence': sequence,
      'appliedCursor': cursor, 'ackCursor': cursor,
      'storeEpoch': identity.storeEpoch,
    };
    final before = await _scalar(fixture, peerStatesKey);
    final invented = ack(store.sync.latestStoredAuthoritativeSequence + 200, '2099-01-01T00:00:00Z');
    await expectLater(endpoint.handleRequest('direct_client_ack', invented), throwsStateError);
    final fakeFloor = await endpoint.handleRequest('direct_client_pull', {
      'deviceId': peerId, 'sinceSequence': invented['ackSequence'],
      'since': invented['ackCursor'],
    });
    expect(fakeFloor['needsSnapshot'], isTrue);
    expect(await _scalar(fixture, peerStatesKey), before);

    final manifest = await endpoint.handleRequest('direct_client_snapshot_manifest',
        {'deviceId': peerId});
    for (var i = 0; i < (manifest['totalChunks'] as int); i++) {
      await endpoint.handleRequest('direct_client_snapshot_chunk', {
        'deviceId': peerId, 'index': i, 'jobId': manifest['jobId'],
      });
    }
    final scopeKey = base64Url.encode(utf8.encode(jsonEncode([
      identity.storeId, identity.branchId, identity.storeEpoch,
      identity.deviceId, peerId,
    ])));
    final receiptKey = '${DirectHostSyncEndpoint.issuedSnapshotKeyPrefix}$scopeKey';
    final snapshot = jsonDecode((await _scalar(fixture, receiptKey))!) as Map;
    final snapshotSeq = snapshot['sequence'] as int;
    final snapshotCursor = snapshot['cursor'] as String;
    await endpoint.handleRequest('direct_client_ack', {
      ...ack(snapshotSeq, snapshotCursor), 'snapshotJobId': manifest['jobId'],
    });

    // The authenticated device must also be the actual envelope and V2 origin.
    // A contradictory change must not be accepted or alter durable ACK state.
    const productId = 'PR-DIRECT-ORIGIN-WITNESS';
    final product = Product(id: productId, name: 'Origin-bound fixture',
        code: 'DIRECT-ORIGIN', price: 9, cost: 4, stock: 0,
        category: 'General', trackStock: false,
        storeId: identity.storeId, branchId: identity.branchId);
    Map<String, dynamic> draft(String origin, String metaOrigin) => {
      'id': 'direct-origin-command', 'entityType': 'product',
      'entityId': productId, 'operation': 'upsert', 'deviceId': origin,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'storeId': identity.storeId, 'branchId': identity.branchId,
      'storeEpoch': identity.storeEpoch, 'sequence': 0,
      'payload': {...product.toJson(), '_syncV2': {
        'kind': 'draftCommand', 'requestId': 'direct-origin-command',
        'sourceDeviceId': metaOrigin, 'sourceRole': 'client',
      }},
    };
    final ackBeforeForgery = await _scalar(fixture, peerStatesKey);
    final eventsBefore = (await fixture.database.customSelect(
        'SELECT id FROM sync_events ORDER BY id').get()).map((r) => r.data).toList();
    for (final change in [draft('other-device', peerId), draft(peerId, 'other-device')]) {
      await expectLater(endpoint.handleRequest('direct_client_push', {
        'deviceId': peerId, 'sequence': snapshotSeq + 200, 'changes': [change],
      }), throwsStateError);
    }
    expect(store.catalog.productById(productId), isNull);
    expect((await fixture.database.customSelect(
        "SELECT id FROM products WHERE id='$productId'").get()), isEmpty);
    expect((await fixture.database.customSelect('SELECT id FROM sync_events ORDER BY id').get())
        .map((r) => r.data).toList(), eventsBefore);
    expect(await _scalar(fixture, peerStatesKey), ackBeforeForgery);

    final push = await endpoint.handleRequest('direct_client_push', {
      'deviceId': peerId, 'sequence': snapshotSeq + 200,
      'changes': [draft(peerId, peerId)],
    });
    expect(push['ackIds'], ['direct-origin-command']);
    expect(store.catalog.productById(productId)?.name, 'Origin-bound fixture');
    final durableProduct = await fixture.database.customSelect(
        "SELECT name FROM products WHERE id='$productId'").getSingle();
    expect(durableProduct.read<String>('name'), 'Origin-bound fixture');
    final afterPush = SyncDeviceStateStore.loadPeerStates()
        .singleWhere((s) => s.deviceId == peerId);
    expect(afterPush.lastAckSequence, snapshotSeq);
    expect(afterPush.lastAppliedSequence, snapshotSeq);

    final pull = await endpoint.handleRequest('direct_client_pull', {
      'deviceId': peerId, 'storeEpoch': identity.storeEpoch,
      'sinceSequence': snapshotSeq, 'since': snapshotCursor,
    });
    expect(pull['needsSnapshot'], isFalse);
    final generated = pull['generatedSequence'] as int;
    final cursor = pull['generatedAt'] as String;
    expect(generated, greaterThan(snapshotSeq));
    final delivered = <dynamic>[...(pull['changes'] as List)];
    for (var i = 1; i < (pull['totalChunks'] as int); i++) {
      final response = await endpoint.handleRequest('direct_client_pull_chunk', {
        'deviceId': peerId, 'pullId': pull['pullId'], 'chunkIndex': i,
      });
      delivered.addAll(response['changes'] as List);
    }
    expect(delivered.where((change) => change['entityId'] == productId), isNotEmpty);
    final issuedKey = '${DirectHostSyncEndpoint.issuedPullKeyPrefix}$scopeKey';
    final issued = jsonDecode((await _scalar(fixture, issuedKey))!) as Map;
    expect(issued['sequence'], generated);
    expect(DateTime.parse(issued['cursor'] as String).isAtSameMomentAs(DateTime.parse(cursor)), isTrue);
    final beforeAck = await _scalar(fixture, peerStatesKey);
    await expectLater(endpoint.handleRequest('direct_client_ack',
        ack(generated + 1, cursor)), throwsStateError);
    await expectLater(endpoint.handleRequest('direct_client_ack',
        ack(generated, '2099-01-01T00:00:00Z')), throwsStateError);
    expect(await _scalar(fixture, peerStatesKey), beforeAck);
    final accepted = await endpoint.handleRequest('direct_client_ack', ack(generated, cursor));
    expect(accepted['ackSequence'], generated);
    final persisted = jsonDecode((await _scalar(fixture, peerStatesKey))!) as List;
    final matching = persisted.cast<Map>().singleWhere((p) => p['deviceId'] == peerId);
    expect(matching['lastAckSequence'], generated);
    expect(matching['lastAppliedSequence'], generated);
    expect(DateTime.parse(matching['lastAckCursor'] as String).isAtSameMomentAs(DateTime.parse(cursor)), isTrue);
  });
}
