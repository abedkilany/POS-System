import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/authenticated_peer_session.dart';
import 'package:ventio/core/services/direct_peer_connection_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_peer_signaling_service.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

class _LoopbackPeerSession implements SecurePeerSession {
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  late _LoopbackPeerSession remote;

  @override
  String get transportType => 'direct-loopback-fixture';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    remote._messages.add(<String, dynamic>{'type': type, ...payload});
  }

  @override
  Future<void> close() => _messages.close();
}

class _FixtureDirectHostManager extends DirectPeerHostManager {
  _FixtureDirectHostManager({
    required super.store,
    required super.signalingService,
    required super.signalingSettings,
    required super.iceServers,
    required super.iceTransportPolicy,
    required super.iceCandidatePoolSize,
    required super.onAuthenticated,
    required super.onStopped,
    required this.hostConnection,
    required this.started,
  });

  final SecurePeerSession hostConnection;
  final Completer<void> started;
  int starts = 0;

  @override
  Future<void> start() async {
    starts += 1;
    await onAuthenticated('DV-R17-A04-DIRECT-CLIENT', hostConnection);
    if (!started.isCompleted) started.complete();
  }

  @override
  Future<void> close() => hostConnection.close();
}

SyncChange _clientProductChange(AppIdentity hostIdentity) {
  final now = DateTime.utc(2026, 12, 29, 12);
  return SyncChange(
    id: 'r17-w3-aux067-direct-product-command',
    entityType: 'product',
    entityId: 'r17-w3-aux067-direct-product',
    operation: 'create',
    deviceId: 'DV-R17-A04-DIRECT-CLIENT',
    storeId: hostIdentity.storeId,
    branchId: hostIdentity.branchId,
    storeEpoch: hostIdentity.storeEpoch,
    createdAt: now,
    payload: <String, dynamic>{
      'id': 'r17-w3-aux067-direct-product',
      'name': 'Direct listener restart product',
      'code': 'R17-AUX067-DIRECT',
      'price': 17,
      'cost': 8,
      'stock': 2,
      'category': 'R17 Direct listener',
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'storeId': hostIdentity.storeId,
      'branchId': hostIdentity.branchId,
      'version': 1,
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-04 AUX-067 listener retry accepts and replays a scoped Direct peer command',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);
      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(
          activeSyncTransport: 'direct',
        ),
      );

      final controllerSource = readDartLibrarySource(
        'lib/core/sync_unified/direct_sync_transport_adapter.dart',
      );
      final authenticated = extractDartMethodSource(
        controllerSource,
        'Future<void> _onHostClientAuthenticated(',
      );
      expect(authenticated, contains('DirectPeerHostEndpoint('));
      expect(
        authenticated,
        contains('onRequest: DirectHostSyncEndpoint(store).handleRequest'),
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstIceFailure = Completer<void>();
      final managerStarted = Completer<void>();
      var iceAttempts = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/ice-config') {
          iceAttempts += 1;
          request.response.statusCode = iceAttempts == 1
              ? HttpStatus.internalServerError
              : HttpStatus.notFound;
          await request.response.close();
          if (iceAttempts == 1 && !firstIceFailure.isCompleted) {
            firstIceFailure.complete();
          }
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      final hostRaw = _LoopbackPeerSession();
      final clientRaw = _LoopbackPeerSession();
      hostRaw.remote = clientRaw;
      clientRaw.remote = hostRaw;
      final sessionKey = List<int>.generate(32, (index) => index + 1);
      final expiresAt = DateTime.now().toUtc().add(const Duration(minutes: 5));
      final hostConnection = AuthenticatedPeerSession(
        inner: hostRaw,
        sessionId: 'r17-w3-aux067-active-session',
        sessionKey: sessionKey,
        expiresAt: expiresAt,
      );
      final clientConnection = AuthenticatedPeerSession(
        inner: clientRaw,
        sessionId: 'r17-w3-aux067-active-session',
        sessionKey: sessionKey,
        expiresAt: expiresAt,
      );
      final clientRequests = DirectPeerRequestSession(clientConnection);
      addTearDown(clientRequests.close);

      var managerStarts = 0;
      _FixtureDirectHostManager? activeManager;
      final adapter = DirectSyncTransportAdapter(
        fixture.store,
        settings: DirectSyncSettings(
          apiBaseUrl: 'http://127.0.0.1:${server.port}',
          peerDeviceId: 'DV-R17-A04-DIRECT-CLIENT',
        ),
        hostManagerFactory: ({
          required store,
          required signalingService,
          required signalingSettings,
          required iceServers,
          required iceTransportPolicy,
          required iceCandidatePoolSize,
          required onAuthenticated,
          onStopped,
        }) {
          final manager = _FixtureDirectHostManager(
            store: store,
            signalingService: signalingService,
            signalingSettings: signalingSettings,
            iceServers: iceServers,
            iceTransportPolicy: iceTransportPolicy,
            iceCandidatePoolSize: iceCandidatePoolSize,
            onAuthenticated: onAuthenticated,
            onStopped: onStopped,
            hostConnection: hostConnection,
            started: managerStarted,
          );
          activeManager = manager;
          managerStarts += 1;
          return manager;
        },
      );
      addTearDown(adapter.stopHostIfSupported);

      final startup = await tester.runAsync(() => adapter.syncNow());
      await tester.runAsync(
        () => firstIceFailure.future.timeout(const Duration(seconds: 5)),
      );
      expect(startup?.ok, isTrue);
      await tester.runAsync(
        () => managerStarted.future.timeout(const Duration(seconds: 6)),
      );
      expect(iceAttempts, 2);
      expect(managerStarts, 1);
      expect(activeManager?.starts, 1);

      final hostIdentity = fixture.store.runtime.identity;
      final accepted = _clientProductChange(hostIdentity);
      final foreign = accepted.copyWith(
        id: 'r17-w3-aux067-foreign-command',
        entityId: 'r17-w3-aux067-foreign-product',
        storeId: 'ST-FOREIGN-R17',
        payload: <String, dynamic>{
          ...accepted.payload,
          'id': 'r17-w3-aux067-foreign-product',
          'storeId': 'ST-FOREIGN-R17',
        },
      );
      Future<Map<String, dynamic>> push(List<SyncChange> changes) =>
          clientRequests.sendRequest(
            'direct_client_push',
            <String, dynamic>{
              'deviceId': 'DV-R17-A04-DIRECT-CLIENT',
              'sequence': 0,
              'changes': changes.map((change) => change.toJson()).toList(),
            },
            timeout: const Duration(seconds: 5),
          );

      final response = await tester.runAsync(() => push([accepted, foreign]));
      expect(response?['ok'], isTrue);
      expect(response?['ackIds'], <String>[accepted.id]);
      expect(
        (response?['rejected'] as List<dynamic>).any(
          (item) => (item as Map)['id'] == foreign.id,
        ),
        isTrue,
      );
      final durableProduct = await tester.runAsync(() => fixture.database
          .customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[
              Variable<String>(accepted.entityId),
            ],
          )
          .getSingle());
      expect(
        (jsonDecode(durableProduct!.read<String>('payload_json'))
            as Map<String, dynamic>)['name'],
        'Direct listener restart product',
      );
      final foreignProduct = await tester.runAsync(() => fixture.database
          .customSelect(
            'SELECT id FROM products WHERE id = ?',
            variables: <Variable<Object>>[
              Variable<String>(foreign.entityId),
            ],
          )
          .get());
      expect(foreignProduct, isEmpty);
      final replay = await tester.runAsync(() => push([accepted]));
      expect(replay?['ok'], isTrue);
      expect(replay?['ackIds'], <String>[accepted.id]);
      final storedCommands = await tester.runAsync(() => fixture.database
          .customSelect(
            "SELECT id FROM sync_events WHERE entity_type = 'product' AND entity_id = ?",
            variables: <Variable<Object>>[
              Variable<String>(accepted.entityId),
            ],
          )
          .get());
      expect(storedCommands, hasLength(1));
      expect(fixture.store.catalog.productById(accepted.entityId)?.name,
          'Direct listener restart product');

      await tester.runAsync(adapter.stopHostIfSupported);
    },
  );
}
