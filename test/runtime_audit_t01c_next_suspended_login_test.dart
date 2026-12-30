import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _SuspendedLoginHostPeer implements SecurePeerSession {
  _SuspendedLoginHostPeer(this.snapshot);

  final Map<String, dynamic> snapshot;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];

  @override
  String get transportType => 'direct';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') {
      throw StateError('unexpected suspended-login frame: $type');
    }
    requests.add(Map<String, dynamic>.from(payload));
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    final kind = payload['requestKind'].toString();
    Map<String, dynamic> response;
    if (kind == 'direct_client_snapshot_manifest') {
      response = <String, dynamic>{
        'ok': true,
        'totalChunks': chunks.length,
        'jobId': chunks.first['jobId'],
        'generatedAt': snapshot['syncGeneratedAt'],
        'generatedSequence': snapshot['syncGeneratedSequence'],
        'snapshotKind': snapshot['snapshotKind'],
      };
    } else if (kind == 'direct_client_snapshot_chunk') {
      final index = (payload['index'] as num).toInt();
      response = <String, dynamic>{
        'ok': true,
        'chunk': chunks[index],
        'index': index,
        'totalChunks': chunks.length,
      };
    } else if (kind == 'direct_client_ack') {
      response = const <String, dynamic>{'ok': true};
    } else {
      throw StateError('unexpected suspended-login peer request: $kind');
    }
    _messages.add(<String, dynamic>{
      'type': 'direct_response',
      'requestId': payload['requestId'],
      ...response,
    });
  }

  @override
  Future<void> close() => _messages.close();
}

Future<M03Fixture> m03OpenClientFixture(WidgetTester tester) async =>
    (await tester.runAsync(() => M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    )))!;

Future<M03Fixture> m03OpenDirectClientFixture(
  WidgetTester tester, {
  File? file,
}) async =>
    (await tester.runAsync(() => M03Fixture.open(
      file: file,
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    )))!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() async {
    await LocalDatabaseService.flushPendingWrites();
    await LocalDatabaseService.resetForTesting();
  });

  testWidgets(
    'SEC-014.sync and cross_module resume only after the Direct receiver applies a Host snapshot and ACKs it',
    (tester) async {
      final host = await M03Fixture.open(role: DeviceRole.host);
      final hostIdentity = host.store.runtime.identity;
      const productId = 'sec014-direct-resume-host-product';
      await host.store.catalog.addOrUpdateProduct(Product(
        id: productId,
        name: 'SEC-014 Host receiver marker',
        code: 'SEC014-RESUME-HOST',
        price: 31,
        cost: 12,
        stock: 6,
        category: 'SEC-014 controlled peer witness',
        storeId: hostIdentity.storeId,
        branchId: hostIdentity.branchId,
      ));
      final snapshot = await host.store.recovery
          .exportUnifiedSnapshotEnvelope(kind: 'full_store');
      expect(snapshot, isNotNull);
      await host.close();

      final client = await m03OpenDirectClientFixture(tester);
      addTearDown(client.close);
      await client.store.runtime.updateIdentityDuringSetup(
        client.store.runtime.identity.copyWith(
          storeId: hostIdentity.storeId,
          branchId: hostIdentity.branchId,
          hostDeviceId: hostIdentity.deviceId,
          deviceToken: 'sec014-controlled-peer-grant',
          activeSyncTransport: 'direct',
        ),
      );
      await DirectSyncSettings(
        apiBaseUrl: 'https://sec014-sync.example.test',
        peerDeviceId: hostIdentity.deviceId,
        setupComplete: true,
      ).save();
      await client.store.runtime.markSuspendedByHost(reason: 'Host review');

      final peer = _SuspendedLoginHostPeer(snapshot!);
      final adapter = DirectSyncTransportAdapter(
        client.store,
        clientSessionFactory: () async => DirectPeerRequestSession(peer),
      );
      addTearDown(adapter.stopHostIfSupported);
      await tester.pumpWidget(m03App(LoginGatePage(
        store: client.store,
        child: const Text('resumed protected child route'),
        onLocaleChanged: (_) {},
        checkDeviceAccess: ({
          required storeId,
          required branchId,
          required deviceId,
          required deviceToken,
        }) async {
          expect(storeId, hostIdentity.storeId);
          expect(branchId, hostIdentity.branchId);
          expect(deviceId, client.store.sync.deviceId);
          expect(deviceToken, isNotEmpty);
          return const AccountDeviceAccessResult(ok: true, authorized: true);
        },
        resumeSync: (store) => adapter.rebuildFromHostSnapshot(),
      )));

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(client.store.runtime.isSuspendedByHost, isFalse);
      expect(peer.requests.map((request) => request['requestKind']).toList(), [
        'direct_client_snapshot_manifest',
        for (var index = 0;
            index < (snapshot['snapshotChunks'] as List).length;
            index++)
          'direct_client_snapshot_chunk',
        'direct_client_ack',
      ]);
      final ack = peer.requests.last;
      expect(ack['deviceId'], client.store.sync.deviceId);
      expect(ack['ackSequence'], ack['appliedSequence']);
      expect(client.store.catalog.productById(productId)?.name,
          'SEC-014 Host receiver marker');
      final durableProduct = await client.database.customSelect(
        'SELECT payload_json FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingleOrNull();
      expect(durableProduct, isNotNull);
      expect(
        (jsonDecode(durableProduct!.read<String>('payload_json'))
            as Map<String, dynamic>)['name'],
        'SEC-014 Host receiver marker',
      );
      expect(
        jsonDecode(LocalDatabaseService.getString('app_identity_v1')!)
            ['hostDeviceId'],
        hostIdentity.deviceId,
      );

      expect(
        await client.store.security.login('owner', M03Fixture.ownerPassword),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.text('resumed protected child route'), findsOneWidget);
    },
  );

  testWidgets(
    'SEC-014.normal and failure_atomicity authorized Direct status waits for peer ACK and retries a late local fault',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'r18_a03_sec014_direct_resume_',
      );
      final databaseFile = File('${directory.path}/sec014-direct.sqlite');
      M03Fixture? fixture;
      var accessCalls = 0;
      var peerAckCalls = 0;
      final peerAckEntered = Completer<void>();
      final releasePeerAck = Completer<UnifiedSyncResult>();
      try {
        final activeFixture = await m03OpenDirectClientFixture(
          tester,
          file: databaseFile,
        );
        fixture = activeFixture;
        await activeFixture.store.runtime.updateIdentityDuringSetup(
          activeFixture.store.runtime.identity.copyWith(
            deviceToken: 'sec014-controlled-grant',
            activeSyncTransport: 'direct',
          ),
        );
        await activeFixture.store.runtime.markSuspendedByHost(reason: 'Host review');
        final before = <String, String?>{
          'client_suspended_by_host_v1':
              LocalDatabaseService.getString('client_suspended_by_host_v1'),
          'client_suspended_by_host_reason_v1':
              LocalDatabaseService.getString('client_suspended_by_host_reason_v1'),
          'client_suspended_by_host_updated_at_v1': LocalDatabaseService.getString(
            'client_suspended_by_host_updated_at_v1',
          ),
        };
        final database = activeFixture.database;
        await database.customStatement('''
          CREATE TEMP TRIGGER r18_sec014_reject_late_resume_write
          BEFORE INSERT ON settings
          WHEN NEW.key = 'client_suspended_by_host_reason_v1'
          BEGIN SELECT RAISE(ABORT, 'R18 Direct resume late local write failure'); END
        ''');
        await tester.pumpWidget(m03App(LoginGatePage(
          store: activeFixture.store,
          child: const Text('protected app route'),
          onLocaleChanged: (_) {},
          checkDeviceAccess: ({
            required storeId,
            required branchId,
            required deviceId,
            required deviceToken,
          }) async {
            accessCalls++;
            expect(storeId, 'ST-M03AUDIT');
            expect(branchId, 'BR-M03AUDIT');
            expect(deviceId, activeFixture.store.sync.deviceId);
            expect(deviceToken, isNotEmpty);
            return const AccountDeviceAccessResult(ok: true, authorized: true);
          },
          resumeSync: (store) async {
            peerAckCalls++;
            expect(store, same(activeFixture.store));
            if (peerAckCalls == 1) {
              peerAckEntered.complete();
              return releasePeerAck.future;
            }
            return const UnifiedSyncResult(ok: true, message: 'Peer ACK applied');
          },
        )));

        await tester.tap(find.byType(FilledButton));
        await tester.pump();
        await peerAckEntered.future;
        expect(accessCalls, 1);
        expect(peerAckCalls, 1);
        expect(activeFixture.store.runtime.isSuspendedByHost, isTrue);
        releasePeerAck.complete(
          const UnifiedSyncResult(ok: true, message: 'Peer ACK applied'),
        );
        await tester.pumpAndSettle();
        expect(accessCalls, 1);
        expect(peerAckCalls, 1);
        expect(activeFixture.store.runtime.isSuspendedByHost, isTrue);
        for (final entry in before.entries) {
          expect(LocalDatabaseService.getString(entry.key), entry.value);
        }
        final durablePreimage = await database.customSelect(
          '''SELECT key, value FROM settings
             WHERE key IN (
               'client_suspended_by_host_v1',
               'client_suspended_by_host_reason_v1',
               'client_suspended_by_host_updated_at_v1'
             ) ORDER BY key''',
        ).get();
        expect(durablePreimage, hasLength(3));
        expect(
          durablePreimage.singleWhere((row) =>
              row.data['key'] == 'client_suspended_by_host_v1').data['value'],
          'true',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r18_sec014_reject_late_resume_write',
        );

        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(accessCalls, 2);
        expect(peerAckCalls, 2);
        expect(activeFixture.store.runtime.isSuspendedByHost, isFalse);
        expect(
          LocalDatabaseService.getString('client_suspended_by_host_v1'),
          'false',
        );
        final durableResume = await database.customSelect(
          '''SELECT key, value FROM settings
             WHERE key IN (
               'client_suspended_by_host_v1',
               'client_suspended_by_host_reason_v1',
               'client_suspended_by_host_updated_at_v1'
             ) ORDER BY key''',
        ).get();
        expect(durableResume, hasLength(3));
        expect(
          durableResume.singleWhere((row) =>
              row.data['key'] == 'client_suspended_by_host_v1').data['value'],
          'false',
        );
        expect(
          durableResume.map((row) => row.data['value'].toString()).join('|'),
          isNot(contains('sec014-controlled-grant')),
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await activeFixture.close();
        fixture = await M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.directConnected,
          preserveExistingIdentity: true,
        );
        expect(fixture!.store.runtime.isSuspendedByHost, isFalse);
        expect(
          LocalDatabaseService.getString('client_suspended_by_host_reason_v1'),
          '',
        );
        expect(
          DateTime.tryParse(LocalDatabaseService.getString(
                'client_suspended_by_host_updated_at_v1',
              ) ??
              ''),
          isNotNull,
        );
      } finally {
        await fixture?.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    },
  );

  testWidgets(
    'SEC-014.permissions denied Direct status never reaches peer sync or clears suspension',
    (tester) async {
      final fixture = await m03OpenDirectClientFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          deviceToken: 'sec014-denied-grant',
          activeSyncTransport: 'direct',
        ),
      );
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      var accessCalls = 0;
      var peerAckCalls = 0;
      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkDeviceAccess: ({
          required storeId,
          required branchId,
          required deviceId,
          required deviceToken,
        }) async {
          accessCalls++;
          expect(storeId, fixture.store.runtime.identity.storeId);
          expect(branchId, fixture.store.runtime.identity.branchId);
          expect(deviceId, fixture.store.sync.deviceId);
          expect(deviceToken, isNotEmpty);
          return const AccountDeviceAccessResult(
            ok: true,
            authorized: false,
            suspended: true,
            message: 'device_suspended',
          );
        },
        resumeSync: (store) async {
          peerAckCalls++;
          return const UnifiedSyncResult(ok: true);
        },
      )));

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(accessCalls, 1);
      expect(peerAckCalls, 0);
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      expect(
        LocalDatabaseService.getString('client_suspended_by_host_v1'),
        'true',
      );
      expect(find.text('protected app route'), findsNothing);
    },
  );

  testWidgets(
    'SEC-014.permissions suspended LoginGate exposes only the device status callback',
    (tester) async {
      final fixture = await m03OpenClientFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(deviceToken: 'sec014-client-token'),
      );
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      final entered = Completer<void>();
      final release = Completer<UnifiedSyncResult>();
      var calls = 0;

      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkResumeStatus: (store) {
          calls++;
          expect(store.runtime.identity.isClient, isTrue);
          expect(store.runtime.identity.deviceToken, isNotEmpty);
          entered.complete();
          return release.future;
        },
      )));

      expect(find.text('protected app route'), findsNothing);
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await entered.future;
      expect(calls, 1);
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      expect(find.text('protected app route'), findsNothing);
      release.complete(const UnifiedSyncResult(ok: false, message: 'still suspended'));
      await tester.pumpAndSettle();
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
    },
  );

  testWidgets(
    'SEC-014.normal and cross_module apply a peer status result through the mounted LoginGate route',
    (tester) async {
      final fixture = await m03OpenClientFixture(tester);
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      var calls = 0;

      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkResumeStatus: (store) async {
          calls++;
          expect(store, same(fixture.store));
          await store.runtime.clearSuspendedByHost();
          return const UnifiedSyncResult(ok: true, message: 'Host status applied');
        },
      )));

      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(fixture.store.runtime.isSuspendedByHost, isFalse);
      expect(find.text('client_suspended_by_host'), findsNothing);
      expect(find.text('protected app route'), findsNothing);
    },
  );

  testWidgets(
    'SEC-014.retry_idempotency suppresses an overlapping Direct status check and allows a later genuine check',
    (tester) async {
      final fixture = await m03OpenDirectClientFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          deviceToken: 'sec014-retry-grant',
          activeSyncTransport: 'direct',
        ),
      );
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      final peerAckEntered = Completer<void>();
      final releasePeerAck = Completer<UnifiedSyncResult>();
      var accessCalls = 0;
      var peerAckCalls = 0;

      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkDeviceAccess: ({
          required storeId,
          required branchId,
          required deviceId,
          required deviceToken,
        }) async {
          accessCalls++;
          expect(storeId, fixture.store.runtime.identity.storeId);
          expect(branchId, fixture.store.runtime.identity.branchId);
          expect(deviceId, fixture.store.sync.deviceId);
          expect(deviceToken, isNotEmpty);
          return const AccountDeviceAccessResult(ok: true, authorized: true);
        },
        resumeSync: (store) {
          peerAckCalls++;
          if (peerAckCalls == 1) {
            peerAckEntered.complete();
            return releasePeerAck.future;
          }
          return Future<UnifiedSyncResult>.value(
            const UnifiedSyncResult(ok: true),
          );
        },
      )));

      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await peerAckEntered.future;
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      expect(accessCalls, 1);
      expect(peerAckCalls, 1);
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      releasePeerAck.complete(const UnifiedSyncResult(ok: true));
      await tester.pumpAndSettle();
      expect(accessCalls, 1);
      expect(peerAckCalls, 1);
      expect(fixture.store.runtime.isSuspendedByHost, isFalse);

      await fixture.store.runtime.markSuspendedByHost(reason: 'New host review');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(accessCalls, 2);
      expect(peerAckCalls, 2);
      expect(fixture.store.runtime.isSuspendedByHost, isFalse);
    },
  );

  testWidgets(
    'SEC-014.concurrency rejects overlapping status taps and failure leaves the suspension intact for retry',
    (tester) async {
      final fixture = await m03OpenClientFixture(tester);
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      final entered = Completer<void>();
      final release = Completer<UnifiedSyncResult>();
      var calls = 0;

      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkResumeStatus: (store) {
          calls++;
          if (calls == 1) {
            entered.complete();
            return release.future;
          }
          return store.runtime.clearSuspendedByHost().then(
            (_) => const UnifiedSyncResult(
              ok: true,
              message: 'Host status applied',
            ),
          );
        },
      )));

      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await entered.future;
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      expect(calls, 1);
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);

      release.complete(const UnifiedSyncResult(ok: false, message: 'peer unavailable'));
      await tester.pumpAndSettle();
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(fixture.store.runtime.isSuspendedByHost, isFalse);
    },
  );

  testWidgets(
    'SEC-014.concurrency discards a delayed resume result after client scope changes',
    (tester) async {
      final fixture = await m03OpenClientFixture(tester);
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      final requestedDeviceToken = fixture.store.runtime.identity.deviceToken;
      final entered = Completer<void>();
      final release = Completer<UnifiedSyncResult>();

      await tester.pumpWidget(m03App(LoginGatePage(
        store: fixture.store,
        child: const Text('protected app route'),
        onLocaleChanged: (_) {},
        checkResumeStatus: (store) {
          expect(store.runtime.identity.deviceToken, requestedDeviceToken);
          entered.complete();
          return release.future;
        },
      )));
      await tester.tap(find.byType(FilledButton));
      await tester.pump();
      await entered.future;

      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(deviceToken: 'new-device-token'),
      );
      release.complete(
        const UnifiedSyncResult(ok: true, message: 'Old device resumed'),
      );
      await tester.pumpAndSettle();

      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      expect(find.text('Old device resumed'), findsNothing);
      expect(find.text('protected app route'), findsNothing);
    },
  );

  test('SEC-014 route scope: Direct status, peer sync/ACK and atomic clear; LAN retains active sync behavior', () async {
    final loginSource = await File('lib/features/security/login_gate_page_methods_01.dart')
        .readAsString();
    final factorySource = await File('lib/core/sync_unified/unified_auto_sync_controller.dart')
        .readAsString();
    final directAdapterSource = await File('lib/core/sync_unified/direct_sync_transport_adapter.dart')
        .readAsString();
    final peerProtocolSource = await File('lib/core/services/direct_sync_protocol_service.dart')
        .readAsString();
    final authServiceSource = await File('lib/core/services/account_auth_service.dart')
        .readAsString();

    expect(loginSource, contains('widget.checkResumeStatus?.call(widget.store)'));
    expect(loginSource, contains('widget.checkDeviceAccess!('));
    expect(loginSource, contains('await widget.resumeSync!(widget.store)'));
    expect(loginSource, contains('checkGeneration != _suspensionCheckGeneration'));
    expect(loginSource, contains('currentIdentity.deviceToken == targetIdentity.deviceToken'));
    expect(loginSource, contains('if (!isCurrentScope()) return;'));
    expect(loginSource, contains('if (!isCurrentScope()) {'));
    expect(loginSource, contains('await LocalDatabaseService.setScalarStringsAtomically(\n                suspensionValues,'));
    final accessCheck = loginSource.indexOf('AccountAuthService().checkDeviceAccess(');
    final peerSync = loginSource.indexOf('UnifiedSyncFactory.activeEngine(widget.store).syncNow()', accessCheck);
    final atomicClear = loginSource.indexOf('setScalarStringsAtomically(', peerSync);
    expect(accessCheck, greaterThanOrEqualTo(0));
    expect(peerSync, greaterThan(accessCheck));
    expect(atomicClear, greaterThan(peerSync));
    expect(loginSource, contains('if (result.ok && !result.isDeferred)'));
    expect(loginSource, contains("'client_suspended_by_host_v1': 'false'"));
    expect(loginSource, contains("'client_suspended_by_host_reason_v1': ''"));
    expect(loginSource, contains("'client_suspended_by_host_updated_at_v1': resumedAt"));
    expect(loginSource, contains('widget.store.runtime.refreshUi()'));
    expect(loginSource, contains('else {'));
    expect(loginSource, contains('result = await UnifiedSyncFactory.activeEngine(widget.store).syncNow();'));
    expect(loginSource, contains('await widget.store.runtime.markSuspendedByHost(reason: reason)'));
    expect(loginSource, contains('!access.authorized'));
    expect(loginSource, contains('access.revoked'));
    expect(loginSource, contains('access.wipeRequired'));
    expect(loginSource, contains('access.suspended'));

    expect(factorySource, contains("identity.activeSyncTransportNormalized == 'direct'"));
    expect(factorySource, contains('return directEngine(store);'));
    expect(factorySource, contains('return lanEngine(store'));
    expect(directAdapterSource, contains('runUnifiedSyncOrchestration('));
    expect(authServiceSource, contains("_endpoint('/api/sync/device-access')"));
    expect(authServiceSource, contains("'storeId': cleanStoreId"));
    expect(authServiceSource, contains("'branchId': cleanBranchId"));
    expect(authServiceSource, contains("'deviceId': cleanDeviceId"));
    expect(loginSource, contains('deviceId: widget.store.sync.deviceId'));
    expect(authServiceSource, contains('.timeout(const Duration(seconds: 10))'));
    expect(authServiceSource, contains("'deviceToken': cleanDeviceToken"));

    // Direct peer ACK follows pull apply. It is distinct from the status
    // response and is the active peer-sync boundary for clearing suspension.
    expect(peerProtocolSource, contains("case 'direct_client_ack':"));
    expect(peerProtocolSource, contains("session.sendRequest('direct_client_ack'"));
    expect(peerProtocolSource, contains("'ackSequence': generatedSequence"));
    expect(peerProtocolSource, contains('await _syncCore.applyAuthoritativeChanges'));
  });

  test('SEC-014.permissions Direct status endpoint requires the exact device grant and scopes its read', () async {
    final source = await File('server_api/sync/device-access.js').readAsString();
    expect(source, contains("if (req.method !== 'POST')"));
    expect(source, contains("if (!deviceToken) return res.status(401)"));
    expect(source, contains("String(row.device_token || '') !== deviceToken"));
    expect(source, contains(r'where store_id = ${storeId}'));
    expect(source, contains(r'and branch_id = ${branchId}'));
    expect(source, contains(r'and device_id = ${deviceId}'));
  });

  test('SEC-014.physical_reads_writes and restart trace the persisted local state boundary', () async {
    final stateSource = await File('lib/core/sync_unified/sync_device_state.dart')
        .readAsString();
    final accessSource = await File('lib/data/app_store_access_auth.dart')
        .readAsString();
    final loginSource = await File('lib/data/app_store_identity_users_authentication.dart')
        .readAsString();

    expect(stateSource, contains("'client_suspended_by_host_v1'"));
    expect(stateSource, contains("'client_suspended_by_host_reason_v1'"));
    expect(stateSource, contains("'client_suspended_by_host_updated_at_v1'"));
    expect(accessSource, contains('ClientSuspensionStateStore.markSuspended'));
    expect(accessSource, contains('ClientSuspensionStateStore.clear()'));
    expect(loginSource, contains('if (_isSuspendedByHost) return false;'));
  });

  test('SEC-014.failure_atomicity and restart keep a failed resume locked',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      'r18_a03_sec014_restart_',
    );
    final databaseFile = File('${directory.path}/sec014.sqlite');
    M03Fixture? fixture;
    try {
      fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      final database = fixture.database;
      await fixture.store.runtime.markSuspendedByHost(reason: 'Host review');
      final beforeSuspended =
          LocalDatabaseService.getString('client_suspended_by_host_v1');
      final beforeReason =
          LocalDatabaseService.getString('client_suspended_by_host_reason_v1');
      final beforeUpdatedAt = LocalDatabaseService.getString(
        'client_suspended_by_host_updated_at_v1',
      );
      await database.customStatement('''
        CREATE TEMP TRIGGER r18_a03_reject_resume_reason
        BEFORE INSERT ON settings
        WHEN NEW.key = 'client_suspended_by_host_reason_v1'
        BEGIN SELECT RAISE(ABORT, 'R18 resume clear write failure'); END
      ''');
      try {
        await expectLater(
          LocalDatabaseService.setScalarStringsAtomically(
            <String, String>{
              'client_suspended_by_host_v1': 'false',
              'client_suspended_by_host_reason_v1': '',
              'client_suspended_by_host_updated_at_v1':
                  DateTime.now().toIso8601String(),
            },
          ),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('R18 resume clear write failure'))),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r18_a03_reject_resume_reason',
        );
      }
      expect(fixture.store.runtime.isSuspendedByHost, isTrue);
      expect(
        LocalDatabaseService.getString('client_suspended_by_host_v1'),
        beforeSuspended,
      );
      expect(
        LocalDatabaseService.getString('client_suspended_by_host_reason_v1'),
        beforeReason,
      );
      expect(
        LocalDatabaseService.getString('client_suspended_by_host_updated_at_v1'),
        beforeUpdatedAt,
      );
      final durableRows = await database.customSelect(
        '''
          SELECT key, value FROM settings
          WHERE key IN (
            'client_suspended_by_host_v1',
            'client_suspended_by_host_reason_v1',
            'client_suspended_by_host_updated_at_v1'
          ) ORDER BY key
        ''',
      ).get();
      expect(durableRows, hasLength(3));
      expect(
        durableRows.singleWhere((row) =>
            row.data['key'] == 'client_suspended_by_host_v1').data['value'],
        'true',
      );

      await LocalDatabaseService.setScalarStringsAtomically(
        <String, String>{
          'client_suspended_by_host_v1': 'false',
          'client_suspended_by_host_reason_v1': '',
          'client_suspended_by_host_updated_at_v1':
              DateTime.now().toIso8601String(),
        },
      );
      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      expect(fixture.store.runtime.isSuspendedByHost, isFalse);
      expect(
        LocalDatabaseService.getString('client_suspended_by_host_reason_v1'),
        '',
      );
      expect(
        DateTime.tryParse(LocalDatabaseService.getString(
          'client_suspended_by_host_updated_at_v1',
        ) ?? ''),
        isNotNull,
      );
    } finally {
      await fixture?.close();
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  });
}
