import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 automatic LAN retry replays the same change identity after failed push',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstPushResponseSent = Completer<void>();
      final secondPullReceived = Completer<void>();
      final payloads = <Map<String, dynamic>>[];
      var pushAttempt = 0;
      server.listen((request) async {
        if (request.method == 'POST' && request.uri.path == '/changes/push') {
          final payload = jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
          payloads.add(payload);
          pushAttempt++;
          if (pushAttempt == 1) {
            request.response.statusCode = HttpStatus.serviceUnavailable;
            request.response.write('{"error":"lost first ACK"}');
            await request.response.close();
            firstPushResponseSent.complete();
            return;
          }
          final changes = payload['changes'] as List<dynamic>;
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'ackIds': changes
                .map((change) => (change as Map<String, dynamic>)['id'])
                .toList(),
            'rejected': <Object?>[],
          }));
          await request.response.close();
          return;
        }
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode({'changes': <Object>[] }));
          await request.response.close();
          if (!secondPullReceived.isCompleted) secondPullReceived.complete();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await fixture.store.runtime.updateDeviceName('M03 retry identity payload');
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-auto-sync-retry-identity',
        lastPullCursor: DateTime.utc(2026, 8, 5, 12),
      ).save();
      final firstController = UnifiedAutoLanSyncController(fixture.store);
      await firstController.start();
      await tester.runAsync(() async {
        await firstPushResponseSent.future.timeout(const Duration(seconds: 5));
        for (var attempt = 0; attempt < 50; attempt++) {
          if (fixture.store.sync.queue.any((item) => item.status == 'failed')) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        throw StateError('First automatic push did not become failed.');
      });
      await firstController.stop();

      final retryController = UnifiedAutoLanSyncController(fixture.store);
      await retryController.start();
      await tester.runAsync(
        () => secondPullReceived.future.timeout(const Duration(seconds: 5)),
      );

      expect(pushAttempt, 2);
      final firstIds = (payloads[0]['changes'] as List<dynamic>)
          .map((change) => (change as Map<String, dynamic>)['id'])
          .toSet();
      final retriedIds = (payloads[1]['changes'] as List<dynamic>)
          .map((change) => (change as Map<String, dynamic>)['id'])
          .toSet();
      expect(firstIds, isNotEmpty);
      expect(retriedIds, firstIds);
      expect(
        fixture.store.sync.pendingQueue.where((item) => item.target == 'host'),
        isEmpty,
      );
      await retryController.stop();
    },
  );
}
