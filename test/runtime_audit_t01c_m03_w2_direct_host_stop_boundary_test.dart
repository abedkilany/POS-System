import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 stopped Direct Host does not retry a failed listener start',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstIceFailure = Completer<void>();
      var iceAttempts = 0;
      var signalingConnections = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/ice-config') {
          iceAttempts += 1;
          request.response.statusCode = HttpStatus.internalServerError;
          await request.response.close();
          if (!firstIceFailure.isCompleted) firstIceFailure.complete();
          return;
        }
        if (request.uri.path == '/api/sync/realtime') {
          final socket = await WebSocketTransformer.upgrade(request);
          signalingConnections += 1;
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

      await tester.runAsync(() => adapter.syncNow());
      await tester.runAsync(
        () => firstIceFailure.future.timeout(const Duration(seconds: 5)),
      );
      expect(iceAttempts, 1);
      await tester.runAsync(adapter.stopHostIfSupported);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2200)),
      );

      expect(iceAttempts, 1);
      expect(signalingConnections, 0);
      expect(fixture.store.runtime.identity.isHost, isTrue);
    },
  );
}
