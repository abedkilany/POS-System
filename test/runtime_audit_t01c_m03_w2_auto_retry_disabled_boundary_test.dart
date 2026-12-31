import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'SYS-017 disabled automatic retry preserves a due failed Host queue',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'm03-w2-auto-retry-disabled-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/client.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);

      const productId = 'm03-auto-retry-disabled-product';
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
      final queueItem = fixture.store.sync.queue
          .singleWhere((item) => item.target == 'host');
      await fixture.store.sync.markSyncQueueItemFailed(
        queueItem.id,
        'M03 disabled-auto retry boundary fixture',
      );
      final retryAt = DateTime.now()
          .subtract(const Duration(seconds: 1))
          .toIso8601String();
      await fixture.database.customStatement(
        'UPDATE sync_queue SET next_retry_at = ? WHERE id = ?',
        <Object?>[retryAt, queueItem.id],
      );
      final before = await fixture.database.customSelect(
        'SELECT status, attempts, next_retry_at FROM sync_queue WHERE id = ?',
        variables: <Variable<Object>>[Variable.withString(queueItem.id)],
      ).getSingle();
      expect(before.read<String>('status'), 'failed');
      expect(before.read<String>('next_retry_at'), retryAt);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestPaths = <String>[];
      server.listen((request) async {
        requestPaths.add(request.uri.path);
        request.response.statusCode = HttpStatus.ok;
        request.response.write('{"changes":[]}');
        await request.response.close();
      });
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        intervalSeconds: 60,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-w2-auto-retry-disabled-token',
        lastPullCursor: DateTime.utc(2026, 8, 5, 12),
      ).save();

      final controller = UnifiedAutoLanSyncController(fixture.store);
      addTearDown(controller.stop);
      await controller.start();
      await tester.pump(const Duration(milliseconds: 100));

      expect(requestPaths, isEmpty);
      expect(
        fixture.store.sync.queue.singleWhere((item) => item.id == queueItem.id).status,
        'failed',
      );
      final after = await fixture.database.customSelect(
        'SELECT status, attempts, next_retry_at FROM sync_queue WHERE id = ?',
        variables: <Variable<Object>>[Variable.withString(queueItem.id)],
      ).getSingle();
      expect(after.read<String>('status'), before.read<String>('status'));
      expect(after.read<int>('attempts'), before.read<int>('attempts'));
      expect(
        after.read<String>('next_retry_at'),
        before.read<String>('next_retry_at'),
      );
      await controller.stop();
    },
  );
}
