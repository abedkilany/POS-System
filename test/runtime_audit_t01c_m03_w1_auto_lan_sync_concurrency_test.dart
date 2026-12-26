import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'overlapping automatic LAN triggers keep one Client sync in flight',
    (tester) async {
      final fixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      );
      final store = fixture!.store;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstPushEntered = Completer<void>();
      final releaseFirstPush = Completer<void>();
      final firstAckObserved = Completer<void>();
      var pushCount = 0;
      final pushPayloads = <Map<String, dynamic>>[];
      server.listen((request) async {
        if (request.uri.path == '/changes/push') {
          pushCount += 1;
          final payload =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          pushPayloads.add(payload);
          if (!firstPushEntered.isCompleted) firstPushEntered.complete();
          await releaseFirstPush.future;
          final changes = payload['changes'] as List<dynamic>? ?? const [];
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ackIds': changes
                .whereType<Map>()
                .map((change) => change['id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList(),
            'rejected': <Object?>[],
          }));
        } else if (request.uri.path == '/changes/pull') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'changes': <Object?>[],
            'generatedAt': DateTime.now().toUtc().toIso8601String(),
            'generatedSequence': 0,
            'hasMoreChanges': false,
          }));
        } else if (request.uri.path == '/changes/ack') {
          if (!firstAckObserved.isCompleted) firstAckObserved.complete();
          request.response.statusCode = HttpStatus.ok;
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-w1-auto-lan-concurrency-secret',
        intervalSeconds: 5,
      ).save();
      final controller = UnifiedAutoLanSyncController(store);
      addTearDown(controller.stop);
      await tester.runAsync(controller.start);
      await store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w1-auto-lan-concurrency-first',
          code: 'M03-LAN-AUTO-CONCURRENT-1',
          name: 'LAN automatic concurrency first',
          price: 9,
          cost: 3,
          stock: 0,
          category: 'M03 LAN automatic concurrency',
        ),
      );
      await LanSyncSettings.load().copyWith(autoSyncEnabled: true).save();
      await store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w1-auto-lan-concurrency-second',
          code: 'M03-LAN-AUTO-CONCURRENT-2',
          name: 'LAN automatic concurrency second',
          price: 12,
          cost: 4,
          stock: 0,
          category: 'M03 LAN automatic concurrency',
        ),
      );

      try {
        await tester.runAsync(
          () => firstPushEntered.future.timeout(const Duration(seconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 1200));
        expect(pushCount, 1);
      } finally {
        await tester.runAsync(controller.stop);
        if (!releaseFirstPush.isCompleted) releaseFirstPush.complete();
      }
      await tester.runAsync(
        () => firstAckObserved.future.timeout(const Duration(seconds: 5)),
      );
      expect(pushCount, 1);
      expect(pushPayloads, hasLength(1));
      expect(pushPayloads.single['changes'], isNotEmpty);
      expect(store.sync.pendingChangesForTarget('host'), isEmpty);
    },
  );
}
