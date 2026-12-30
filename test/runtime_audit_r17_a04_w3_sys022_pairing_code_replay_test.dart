import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W3-09 SYS-022 repeated Direct pairing creation sends two fresh codes',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final identity = fixture.store.runtime.identity;
      final requests = <http.Request>[];
      final recordedByIntent = <String, String>{};
      final pairingService = DirectPeerPairingService(
        fixture.store,
        client: MockClient((request) async {
          requests.add(request);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final requestId = body['requestId'] as String;
          final code = recordedByIntent.putIfAbsent(
            requestId,
            () => body['code'] as String,
          );
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'code': code,
              'expiresAt': DateTime.utc(2032).toIso8601String(),
              'storeId': identity.storeId,
              'branchId': identity.branchId,
              'hostDeviceId': identity.deviceId,
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(pairingService.dispose);
      const settings = DirectSyncSettings(
        apiBaseUrl: 'https://sync.example.test',
        peerDeviceId: '',
        setupComplete: true,
      );
      const firstIntent = 'sys022-intent-replay-0001';
      const newIntent = 'sys022-intent-new-code-0002';

      final first = await pairingService.createPairingCode(
        settings,
        requestId: firstIntent,
      );
      final replay = await pairingService.createPairingCode(
        settings,
        requestId: firstIntent,
      );
      final explicitlyNew = await pairingService.createPairingCode(
        settings,
        requestId: newIntent,
      );

      expect(first.ok, isTrue);
      expect(replay.ok, isTrue);
      expect(explicitlyNew.ok, isTrue);
      expect(requests, hasLength(3));
      expect(
        requests.map((request) => request.url.path).toList(),
        everyElement('/api/sync/pairing/create'),
      );
      final requestBodies = requests
          .map((request) => jsonDecode(request.body) as Map<String, dynamic>)
          .toList(growable: false);
      expect(requestBodies.map((body) => body['requestId']).toList(),
          <String>[firstIntent, firstIntent, newIntent]);
      expect(first.code, replay.code);
      expect(explicitlyNew.code, isNot(first.code));
      expect(requestBodies.map((body) => body['code']).toSet(), hasLength(3));
      expect(requestBodies.map((body) => body['storeId']).toSet(),
          {identity.storeId});
      expect(requestBodies.map((body) => body['branchId']).toSet(),
          {identity.branchId});
      expect(requestBodies.map((body) => body['hostDeviceId']).toSet(),
          {identity.deviceId});
      expect(requestBodies.every((body) => body['ttlMinutes'] == 5), isTrue);
      expect(requestBodies.every((body) =>
          !body.containsKey('idempotencyKey') &&
          !body.containsKey('commandId')), isTrue);
      expect(first.code, requestBodies.first['code']);
      expect(explicitlyNew.code, requestBodies.last['code']);

      final authoritySource =
          File('server_api/sync/pairing/create.js').readAsStringSync();
      expect(authoritySource, contains('idx_device_pairing_codes_request'));
      expect(authoritySource, contains('device_pairing_code_requests'));
      expect(authoritySource, contains(r'request_id = ${requestId}'));
      expect(authoritySource, contains('and claimed_at is null'));
      expect(authoritySource,
          isNot(contains('expires_at < now() or claimed_at is not null')));
      expect(authoritySource, contains('on conflict do nothing'));

      // Tie the service-boundary reproduction to the Settings action: each
      // invocation reaches the Direct engine's createPairingCode operation.
      final settingsActions = File(
        'lib/features/settings/settings_page_sync_pairing_actions.dart',
      ).readAsStringSync();
      final createAction = settingsActions.substring(
        settingsActions.indexOf('Future<void> _createDirectPairingCode()'),
        settingsActions.indexOf('Future<void> _clearInvalidPendingChanges()'),
      );
      expect(createAction, contains('UnifiedSyncFactory.directEngine(widget.store)'));
      expect(createAction, contains('requestId: requestId'));
      expect(settingsActions,
          contains('DirectPairingIntentStore.loadOrCreate(widget.store)'));
    },
  );

  test(
    'SYS-022 Settings action retry reuses an ambiguous intent and starts fresh after success',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(fixture.close);
      final requests = <http.Request>[];
      final recordedCodes = <String, String>{};
      final pairingService = DirectPeerPairingService(
        fixture.store,
        client: MockClient((request) async {
          requests.add(request);
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final requestId = body['requestId'] as String;
          final code = recordedCodes.putIfAbsent(
            requestId,
            () => body['code'] as String,
          );
          if (requests.length == 1) {
            throw const SocketException('controlled response lost after create');
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'code': code,
              'expiresAt': DateTime.utc(2032).toIso8601String(),
              'storeId': fixture.store.runtime.identity.storeId,
              'branchId': fixture.store.runtime.identity.branchId,
              'hostDeviceId': fixture.store.runtime.identity.deviceId,
            }),
            200,
            headers: const {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(pairingService.dispose);
      const settings = DirectSyncSettings(
        apiBaseUrl: 'https://sync.example.test',
        peerDeviceId: '',
        setupComplete: true,
      );

      final ambiguous = await pairingService.createPairingCode(settings);
      expect(ambiguous.ok, isFalse);
      final firstIntent = (jsonDecode(requests[0].body)
          as Map<String, dynamic>)['requestId'];
      expect(
        LocalDatabaseService.getString(
          DirectPairingIntentStore.storageKeyFor(fixture.store),
        ),
        firstIntent,
      );
      final retry = await pairingService.createPairingCode(settings);
      expect(retry.ok, isTrue);
      expect(requests[0].body, isNot(requests[1].body));
      final retriedIntent =
          (jsonDecode(requests[1].body) as Map<String, dynamic>)['requestId'];
      expect(retriedIntent, firstIntent);
      expect(retry.code, recordedCodes[firstIntent]);
      expect(
        LocalDatabaseService.getString(
          DirectPairingIntentStore.storageKeyFor(fixture.store),
        ),
        isNull,
      );

      final explicitlyNew = await pairingService.createPairingCode(settings);
      expect(explicitlyNew.ok, isTrue);
      final newIntent =
          (jsonDecode(requests[2].body) as Map<String, dynamic>)['requestId'];
      expect(newIntent, isNot(firstIntent));
      expect(explicitlyNew.code, isNot(retry.code));
    },
  );

  test('SYS-022 rate-limited create retry preserves the same intent', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    final requests = <http.Request>[];
    final pairingService = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        if (requests.length == 1) {
          return http.Response(
            '{"ok":false,"error":"rate limited"}',
            429,
            headers: const {'content-type': 'application/json'},
          );
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'code': body['code'],
            'expiresAt': DateTime.utc(2032).toIso8601String(),
            'storeId': fixture.store.runtime.identity.storeId,
            'branchId': fixture.store.runtime.identity.branchId,
            'hostDeviceId': fixture.store.runtime.identity.deviceId,
          }),
          200,
          headers: const {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(pairingService.dispose);
    const settings = DirectSyncSettings(
      apiBaseUrl: 'https://sync.example.test',
      peerDeviceId: '',
      setupComplete: true,
    );

    expect((await pairingService.createPairingCode(settings)).ok, isFalse);
    expect((await pairingService.createPairingCode(settings)).ok, isTrue);
    final firstIntent =
        (jsonDecode(requests[0].body) as Map<String, dynamic>)['requestId'];
    final retryIntent =
        (jsonDecode(requests[1].body) as Map<String, dynamic>)['requestId'];
    expect(retryIntent, firstIntent);
  });
}
