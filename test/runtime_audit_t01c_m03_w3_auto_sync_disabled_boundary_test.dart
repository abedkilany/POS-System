import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 disabled automatic LAN sync does not start a client pull',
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
      var requestCount = 0;
      server.listen((request) async {
        requestCount++;
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({'changes': <Object>[] }));
        await request.response.close();
      });

      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: false,
        intervalSeconds: 5,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-auto-sync-disabled-boundary',
      ).save();
      final controller = UnifiedAutoLanSyncController(fixture.store);
      await controller.start();

      await tester.pump(const Duration(seconds: 5));

      expect(requestCount, 0);
      await controller.stop();
    },
  );
}
