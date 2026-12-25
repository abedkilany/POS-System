import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 Direct Host sync starts a loopback signaling listener',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(role: DeviceRole.host),
    ))!;
    addTearDown(fixture.close);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final listenerConnected = Completer<void>();
    final listenerRestarted = Completer<void>();
    final signalingSockets = <WebSocket>[];
    final requestPaths = <String>[];
    final hostRoles = <String>[];
    var signalingConnections = 0;
    server.listen((request) async {
      requestPaths.add(request.uri.path);
      if (request.uri.path == '/api/sync/ice-config') {
        hostRoles.add(request.headers.value('X-Device-Role') ?? '');
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      if (request.uri.path == '/api/sync/realtime') {
        final socket = await WebSocketTransformer.upgrade(request);
        signalingSockets.add(socket);
        signalingConnections += 1;
        if (!listenerConnected.isCompleted) listenerConnected.complete();
        if (signalingConnections == 2 && !listenerRestarted.isCompleted) {
          listenerRestarted.complete();
        }
        socket.listen((_) {}, onDone: () {});
        return;
      }
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });

    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: '',
      ),
    );
    addTearDown(adapter.stopHostIfSupported);

    final result = await tester.runAsync(() => adapter.syncNow());
    expect(result?.ok, isTrue);
    await tester.runAsync(
      () => listenerConnected.future.timeout(const Duration(seconds: 5)),
    );
    expect(signalingConnections, 1);
    expect(fixture.store.runtime.identity.isHost, isTrue);

    final replayResult = await tester.runAsync(() => adapter.syncNow());
    expect(replayResult?.ok, isTrue);
    expect(signalingConnections, 1);
    expect(requestPaths, <String>[
      '/api/sync/ice-config',
      '/api/sync/realtime',
    ]);

    await tester.runAsync(() => signalingSockets.first.close());
    await tester.runAsync(
      () => listenerRestarted.future.timeout(const Duration(seconds: 6)),
    );
    expect(signalingConnections, 2);
    expect(fixture.store.runtime.identity.isHost, isTrue);
    expect(requestPaths, <String>[
      '/api/sync/ice-config',
      '/api/sync/realtime',
      '/api/sync/ice-config',
      '/api/sync/realtime',
    ]);
    expect(hostRoles, <String>['host', 'host']);

    await tester.runAsync(adapter.stopHostIfSupported);
  });

  testWidgets('M03 concurrent Direct Host starts share one listener',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(role: DeviceRole.host),
    ))!;
    addTearDown(fixture.close);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final iceRequestSeen = Completer<void>();
    final releaseIceResponse = Completer<void>();
    final listenerConnected = Completer<void>();
    var iceRequests = 0;
    var signalingConnections = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/ice-config') {
        iceRequests += 1;
        if (!iceRequestSeen.isCompleted) iceRequestSeen.complete();
        if (iceRequests == 1) await releaseIceResponse.future;
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      if (request.uri.path == '/api/sync/realtime') {
        final socket = await WebSocketTransformer.upgrade(request);
        signalingConnections += 1;
        if (!listenerConnected.isCompleted) listenerConnected.complete();
        socket.listen((_) {}, onDone: () {});
        return;
      }
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });

    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: '',
      ),
    );
    addTearDown(adapter.stopHostIfSupported);

    final starts = tester.runAsync(
      () => Future.wait([adapter.syncNow(), adapter.syncNow()]),
    );
    await tester.runAsync(
      () => iceRequestSeen.future.timeout(const Duration(seconds: 5)),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(iceRequests, 1);
    releaseIceResponse.complete();
    final results = await starts;
    await tester.runAsync(
      () => listenerConnected.future.timeout(const Duration(seconds: 5)),
    );

    expect(results?.map((result) => result.ok).toList(), <bool>[true, true]);
    expect(iceRequests, 1);
    expect(signalingConnections, 1);
    await tester.runAsync(adapter.stopHostIfSupported);
  });
}
