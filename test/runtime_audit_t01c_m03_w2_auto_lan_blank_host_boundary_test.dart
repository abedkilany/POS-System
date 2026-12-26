import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

List<String> _queueState(M03Fixture fixture) => fixture.store.sync.pendingQueue
    .map((item) => jsonEncode(item.toJson()))
    .toList(growable: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 auto LAN sync skips blank-host work without changing its queue',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    final subscription = server.listen((request) async {
      requests.add('${request.method} ${request.uri.path}');
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{}');
      await request.response.close();
    });
    addTearDown(subscription.cancel);

    await fixture.store.sync.updateAppIdentityLocalOnly(
      fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
    );
    await fixture.store.runtime.updateDeviceName('M03 blank-host boundary');
    expect(fixture.store.sync.pendingQueue, hasLength(1));
    final queueBefore = _queueState(fixture);
    final durableQueueBefore =
        LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey);
    expect(durableQueueBefore, isNotNull);

    await LanSyncSettings(
      host: ' \t ',
      port: server.port,
      autoSyncEnabled: true,
      intervalSeconds: 5,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'M03-blank-host-boundary-secret',
    ).save();

    final controller = UnifiedAutoLanSyncController(fixture.store);
    addTearDown(controller.stop);
    await controller.start();
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(requests, isEmpty);
    expect(_queueState(fixture), queueBefore);
    expect(fixture.store.sync.pendingQueue, hasLength(1));
    expect(
      LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey),
      durableQueueBefore,
    );
    await controller.stop();
  });
}
