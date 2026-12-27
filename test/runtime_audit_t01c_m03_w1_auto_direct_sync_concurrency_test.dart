import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'overlapping automatic Direct starts share one in-flight client bootstrap',
    (tester) async {
      final fixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.directConnected,
        ),
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      final firstRequest = Completer<void>();
      final releaseResponse = Completer<void>();
      server.listen((request) async {
        requests.add(request.uri.path);
        if (!firstRequest.isCompleted) firstRequest.complete();
        await releaseResponse.future;
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('{"error":"injected bootstrap failure"}');
        await request.response.close();
      });
      await DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: 'm03-w1-auto-direct-concurrency-host',
        setupComplete: true,
      ).save();

      final controller = UnifiedAutoDirectSyncController(fixture!.store);
      late Future<void> firstStart;
      try {
        await tester.runAsync(() async {
          firstStart = controller.start();
          await firstRequest.future;
        });
        await tester.runAsync(controller.start);
        expect(requests, <String>['/api/sync/ice-config']);
      } finally {
        if (!releaseResponse.isCompleted) releaseResponse.complete();
        await tester.runAsync(() => firstStart);
        // A failed first bootstrap must release the controller guard so a
        // later automatic start can retry the same transport.
        await tester.runAsync(controller.start);
        expect(requests, <String>[
          '/api/sync/ice-config',
          '/api/sync/ice-config',
        ]);
        controller.stop();
      }
    },
  );
}
