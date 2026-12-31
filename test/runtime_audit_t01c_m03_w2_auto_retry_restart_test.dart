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
  testWidgets('SYS-017 automatic retry resumes a due failed queue after reopen',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-auto-retry-restart-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/client.sqlite');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    addTearDown(() => fixture.close());
    const productId = 'm03-auto-retry-restart-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: productId,
        code: productId,
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03',
      ),
    );
    final hostQueueItem = fixture.store.sync.queue
        .firstWhere((item) => item.target == 'host');
    await fixture.store.sync.markSyncQueueItemFailed(
      hostQueueItem.id,
      'M03 persisted retry fixture',
    );
    await fixture.database.customStatement(
      'UPDATE sync_queue SET next_retry_at = ? WHERE id = ?',
      <Object?>[
        DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String(),
        hostQueueItem.id,
      ],
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(fixture.close);
    fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    expect(fixture.store.sync.queue.singleWhere((item) => item.id == hostQueueItem.id).status,
        'failed');

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final pushStarted = Completer<void>();
    final releasePush = Completer<void>();
    final pushed = Completer<void>();
    var pushCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/changes/push') {
        final payload = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        final changes = payload['changes'] as List<dynamic>? ?? const [];
        pushCount += 1;
        if (!pushStarted.isCompleted) pushStarted.complete();
        await releasePush.future;
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({
          'ackIds': changes
              .map((change) => (change as Map<String, dynamic>)['id'])
              .toList(),
        }));
        await request.response.close();
        if (!pushed.isCompleted) pushed.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write(jsonEncode({'changes': <Object>[]}));
      await request.response.close();
    });

    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: true,
      intervalSeconds: 60,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-w2-auto-retry-restart-token',
      lastPullCursor: DateTime.utc(2026, 8, 5, 12),
    ).save();
    final controller = UnifiedAutoLanSyncController(fixture.store);
    await controller.start();
    await tester.runAsync(
      () => pushStarted.future.timeout(const Duration(seconds: 5)),
    );
    await controller.start();
    releasePush.complete();
    await tester.runAsync(
      () => pushed.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
    expect(pushCount, 1);
    expect(fixture.store.sync.queue.singleWhere((item) => item.id == hostQueueItem.id).status,
        'synced');
    await controller.stop();
  });
}
