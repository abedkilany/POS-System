import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN test connection reads host health and persists device state',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestPath = Completer<String>();
    final requestDeviceId = Completer<String?>();
    final requestToken = Completer<String?>();
    server.listen((request) async {
      if (!requestPath.isCompleted) requestPath.complete(request.uri.path);
      if (!requestDeviceId.isCompleted) {
        requestDeviceId.complete(request.headers.value('X-Device-Id'));
      }
      if (!requestToken.isCompleted) {
        requestToken.complete(request.headers.value('X-Device-Token'));
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });

    final settings = LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-test-connection-token',
    );
    final result = await UnifiedSyncFactory.lanEngine(
      fixture.store,
      settings: settings,
    ).testConnection();

    expect(result.ok, isTrue);
    expect(await requestPath.future, '/health');
    expect(await requestDeviceId.future, fixture.store.runtime.identity.deviceId);
    expect(await requestToken.future, 'm03-test-connection-token');

    final state = SyncDeviceStateStore.load(fixture.store.runtime.identity);
    expect(state.lastSyncTransport, 'lan');
    expect(state.lastSeenAt, isNotNull);
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('host_authoritative_sync_device_state_v1'),
      ],
    ).get();
    expect(rows, hasLength(1));
    final durableState = jsonDecode(rows.single.read<String>('value'))
        as Map<String, dynamic>;
    expect(durableState['lastSyncTransport'], 'lan');
    expect(durableState['lastSeenAt'], isA<String>());
  });

  test('repeated LAN test connection keeps one durable device-state row',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requestCount = 0;
    server.listen((request) async {
      requestCount += 1;
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });

    final engine = UnifiedSyncFactory.lanEngine(
      fixture.store,
      settings: LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-replay-token',
      ),
    );
    final first = await engine.testConnection();
    final firstSeenAt = SyncDeviceStateStore.load(
      fixture.store.runtime.identity,
    ).lastSeenAt;
    final replay = await engine.testConnection();

    expect(first.ok, isTrue);
    expect(replay.ok, isTrue);
    expect(requestCount, 2);
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('host_authoritative_sync_device_state_v1'),
      ],
    ).get();
    expect(rows, hasLength(1));
    final state = SyncDeviceStateStore.load(fixture.store.runtime.identity);
    expect(state.lastSyncTransport, 'lan');
    expect(state.lastSeenAt, isNotNull);
    expect(state.lastSeenAt!.isBefore(firstSeenAt!), isFalse);
  });

  test('overlapping LAN test connections preserve one durable state row',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bothRequestsArrived = Completer<void>();
    final releaseResponses = Completer<void>();
    var requestCount = 0;
    server.listen((request) async {
      requestCount += 1;
      if (requestCount == 2) bothRequestsArrived.complete();
      await releaseResponses.future;
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });

    final engine = UnifiedSyncFactory.lanEngine(
      fixture.store,
      settings: LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-concurrent-test-token',
      ),
    );
    final firstRequest = engine.testConnection();
    final secondRequest = engine.testConnection();
    await bothRequestsArrived.future;
    releaseResponses.complete();
    final results = await Future.wait([firstRequest, secondRequest]);

    expect(results.map((result) => result.ok), everyElement(isTrue));
    expect(requestCount, 2);
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('host_authoritative_sync_device_state_v1'),
      ],
    ).get();
    expect(rows, hasLength(1));
    final state = SyncDeviceStateStore.load(fixture.store.runtime.identity);
    expect(state.lastSyncTransport, 'lan');
    expect(state.lastSeenAt, isNotNull);
  });
}
