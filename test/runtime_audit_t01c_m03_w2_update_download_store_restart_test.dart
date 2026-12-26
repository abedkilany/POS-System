import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 downloaded installer record survives local-store reopen',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'm03-update-store-restart-',
      );
      addTearDown(() => root.delete(recursive: true));
      final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      addTearDown(fixture.close);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const bytes = <int>[77, 48, 51, 45, 82, 69, 83, 84, 65, 82, 84];
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });

      final fileName =
          'm03-store-restart-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9907,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: bytes.length,
      );
      final service = AppUpdateService();
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() async {
        await service.clearDownloadedUpdate();
        if (await artifact.exists()) await artifact.delete();
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      final downloadedPath = await service.downloadUpdate(update);
      expect(requests, 1);
      expect(downloadedPath, artifact.path);
      expect(await artifact.readAsBytes(), bytes);

      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      final reopenedService = AppUpdateService();
      final reopenedPath = await reopenedService.getDownloadedInstallerPath(update);

      expect(reopenedPath, downloadedPath);
      expect(await artifact.readAsBytes(), bytes);
      expect(artifact.existsSync(), isTrue);
      expect(requests, 1);
    },
    skip: !Platform.isWindows,
  );
}
