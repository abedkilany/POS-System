import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 automatic LAN sync skips timer overlap while a pull runs',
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
    final firstPullStarted = Completer<void>();
    final releaseFirstPull = Completer<void>();
    final firstPullFinished = Completer<void>();
    final paths = <String>[];
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        paths.add(request.uri.path);
        if (!firstPullStarted.isCompleted) firstPullStarted.complete();
        await releaseFirstPull.future;
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({'changes': <Object>[]}));
        await request.response.close();
        if (!firstPullFinished.isCompleted) firstPullFinished.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write(jsonEncode({'changed': false}));
      await request.response.close();
    });

    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: true,
      intervalSeconds: 5,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-w2-auto-sync-overlap-token',
      lastPullCursor: DateTime.utc(2026, 8, 5, 12),
    ).save();
    final controller = UnifiedAutoLanSyncController(fixture.store);
    await controller.start();
    await tester.runAsync(
      () => firstPullStarted.future.timeout(const Duration(seconds: 5)),
    );

    await tester.pump(const Duration(seconds: 5));
    expect(paths, <String>['/changes/pull']);
    releaseFirstPull.complete();
    await tester.runAsync(
      () => firstPullFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
    expect(paths, <String>['/changes/pull']);
    await controller.stop();
  });
}
