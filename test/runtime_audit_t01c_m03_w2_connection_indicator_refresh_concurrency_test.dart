import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUX-057 periodic indicator refresh reuses an in-flight Host check',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final firstIceRequest = Completer<void>();
      final releaseIceResponse = Completer<void>();
      final realtimeAttempted = Completer<void>();
      var iceRequests = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/ice-config') {
          iceRequests++;
          if (!firstIceRequest.isCompleted) firstIceRequest.complete();
          await releaseIceResponse.future;
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
          return;
        }
        if (request.uri.path == '/api/sync/realtime') {
          if (!realtimeAttempted.isCompleted) realtimeAttempted.complete();
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: '',
        setupComplete: true,
      ).save();
      addTearDown(() async {
        if (!releaseIceResponse.isCompleted) releaseIceResponse.complete();
        await UnifiedSyncFactory.disposeDirect(fixture.store);
        await server.close(force: true);
        await fixture.close();
      });

      await tester.pumpWidget(
        m03App(Scaffold(body: HostConnectionIndicator(store: fixture.store))),
      );
      await tester.runAsync(
        () => firstIceRequest.future.timeout(const Duration(seconds: 5)),
      );

      await tester.pump(const Duration(seconds: 10));
      expect(iceRequests, 1);

      releaseIceResponse.complete();
      await tester.runAsync(
        () => realtimeAttempted.future.timeout(const Duration(seconds: 5)),
      );
      expect(iceRequests, 1);
    },
  );
}
