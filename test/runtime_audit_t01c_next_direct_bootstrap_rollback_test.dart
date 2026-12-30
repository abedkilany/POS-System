import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/unified_sync_engine.dart';
import 'package:ventio/features/settings/sync_setup_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _BootstrapPeer implements SecurePeerSession {
  _BootstrapPeer(this.envelope);

  final Map<String, dynamic> envelope;
  final _responses = StreamController<Map<String, dynamic>>.broadcast();
  bool rejectManifest = true;
  int manifests = 0;
  int acks = 0;

  @override
  String get transportType => 'controlled-direct-bootstrap';

  @override
  Stream<Map<String, dynamic>> get messages => _responses.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> request) async {
    expect(type, 'direct_request');
    final chunks = envelope['snapshotChunks'] as List;
    final response = <String, dynamic>{
      'type': 'direct_response', 'requestId': request['requestId'], 'ok': true,
    };
    switch (request['requestKind']) {
      case 'direct_client_snapshot_manifest':
        manifests++;
        response.addAll({
          'ok': !rejectManifest,
          'totalChunks': rejectManifest ? 0 : chunks.length,
          'jobId': chunks.first['jobId'],
        });
        break;
      case 'direct_client_snapshot_chunk':
        response['chunk'] = chunks[request['index'] as int];
        break;
      case 'direct_client_ack':
        acks++;
        expect(request['snapshotJobId'], chunks.first['jobId']);
        break;
      default:
        throw StateError('Unexpected Direct bootstrap request.');
    }
    _responses.add(response);
  }

  @override
  Future<void> close() => _responses.close();
}

Future<Map<String, String?>> _durableSetup(M03Fixture fixture) async {
  final values = <String, String?>{};
  for (final key in [
    'app_identity_v1',
    DirectSyncSettings.storageKey,
    'host_authoritative_sync_device_state_v1',
  ]) {
    final row = await fixture.database.customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <drift.Variable<Object>>[drift.Variable<String>(key)],
    ).getSingleOrNull();
    values[key] = row?.read<String>('value');
  }
  return values;
}

Future<void> _wait(WidgetTester tester, bool Function() done) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (done()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('Direct bootstrap did not settle.');
}

void main() {
  testWidgets(
    'AUX-069 mounted Direct setup restores the prior identity and settings when the initial snapshot fails',
    (tester) async {
      m03UseWideView(tester);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-aux069-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      const productId = 'r18-aux069-bootstrap';
      final hostSnapshot = (await tester.runAsync(() async {
        final host = await M03Fixture.open();
        await host.store.catalog.addOrUpdateProduct(Product(
          id: productId, name: 'Host bootstrap product', code: 'R18AUX069',
          price: 6, cost: 2, stock: 0, category: 'Bootstrap recovery',
        ));
        final envelope = await host.store.recovery.exportUnifiedSnapshotEnvelope(
          kind: 'full_store',
        );
        final hostId = host.store.sync.deviceId;
        await host.close();
        return (hostId: hostId, envelope: envelope);
      }))!;
      final secrets = <String, String>{};
      final database = File('${root.path}/client.sqlite');
      final client = (await tester.runAsync(() => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.localOnly,
        pairedHostDeviceId: hostSnapshot.hostId,
        file: database,
        secureStorageValues: secrets,
      )))!;
      await tester.runAsync(() => const DirectSyncSettings(
        apiBaseUrl: 'https://bootstrap.example.test',
        peerDeviceId: 'previous-peer',
      ).save());
      final previous = client.store.runtime.identity.toJson();
      final durableBefore = (await tester.runAsync(() => _durableSetup(client)))!;
      var claims = 0;
      final pairing = DirectPeerPairingService(client.store, client: MockClient((request) async {
        expect(request.url.path, '/api/sync/pairing/claim');
        final body = jsonDecode(request.body) as Map;
        expect(body['code'], 'R18AUX069CODE');
        expect(body['deviceId'], previous['deviceId']);
        claims++;
        return http.Response(jsonEncode({
          'ok': true,
          'storeId': previous['storeId'],
          'branchId': previous['branchId'],
          'hostDeviceId': hostSnapshot.hostId,
          'deviceToken': 'controlled-one-time-claim-token',
        }), 200);
      }));
      addTearDown(pairing.dispose);
      final peer = _BootstrapPeer(hostSnapshot.envelope);
      final adapter = DirectSyncTransportAdapter(
        client.store,
        pairingService: pairing,
        clientSessionFactory: () async => DirectPeerRequestSession(peer),
      );
      addTearDown(adapter.stopHostIfSupported);
      var done = 0;
      await tester.pumpWidget(m03App(SyncSetupPage(
        store: client.store,
        directEngineBuilder: (_) => UnifiedSyncEngine(adapter),
        onDone: () async { done++; },
      )));
      await tester.pump();
      final tr = AppLocalizations.of(tester.element(find.byType(SyncSetupPage)));
      final field = find.byWidgetPredicate((widget) =>
          widget is TextField &&
          widget.decoration?.labelText == tr.text('direct_pairing_code'));
      final connect = find.widgetWithText(FilledButton, tr.text('connect_to_store'));
      await tester.enterText(field, 'R18AUX069CODE');
      await tester.runAsync(() => tester.tap(connect));
      await _wait(tester, () => find.textContaining('retry to finish').evaluate().isNotEmpty);

      expect(claims, 1);
      expect(peer.manifests, 1);
      expect(peer.acks, 0);
      expect(done, 0);
      expect(client.store.runtime.identity.toJson(), previous);
      expect(await tester.runAsync(() => _durableSetup(client)), durableBefore);
      expect(client.store.catalog.productById(productId), isNull);
      final missingProduct = await tester.runAsync(() => client.database.customSelect(
        'SELECT id FROM products WHERE id = ?',
        variables: const <drift.Variable<Object>>[drift.Variable<String>(productId)],
      ).getSingleOrNull());
      expect(missingProduct, isNull);
      final marker = LocalDatabaseService.getString('direct_pairing_pending_bootstrap_v1');
      expect(marker, contains(hostSnapshot.hostId));
      expect(marker, isNot(contains('controlled-one-time-claim-token')));
      expect(secrets['direct_pairing_bootstrap_resume_v1'], contains('controlled-one-time-claim-token'));

      peer.rejectManifest = false;
      await tester.runAsync(() => tester.tap(connect));
      await _wait(tester, () => done == 1);
      expect(claims, 1);
      expect(peer.manifests, 2);
      expect(peer.acks, 1);
      expect(client.store.runtime.identity.hostDeviceId, hostSnapshot.hostId);
      expect(DirectSyncSettings.load().setupComplete, isTrue);
      expect(client.store.catalog.productById(productId)?.name, 'Host bootstrap product');
      expect(LocalDatabaseService.getString('direct_pairing_pending_bootstrap_v1'), isNull);
      expect(secrets['direct_pairing_bootstrap_resume_v1'], isNull);
    },
  );
}
