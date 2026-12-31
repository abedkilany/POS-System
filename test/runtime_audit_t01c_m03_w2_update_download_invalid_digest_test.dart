import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 invalid installer digest leaves no downloaded artifact or record',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const bytes = <int>[77, 48, 51, 45, 66, 65, 68, 72, 65, 83, 72];
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });

      final fileName =
          'm03-invalid-digest-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9905,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sha256: 'intentionally-wrong-digest',
        sizeBytes: bytes.length,
      );
      final service = AppUpdateService();
      addTearDown(() async {
        await service.clearDownloadedUpdate();
        if (await artifact.exists()) await artifact.delete();
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      await expectLater(
        service.downloadUpdate(update),
        throwsA(isA<StateError>()),
      );

      expect(requests, 1);
      expect(artifact.existsSync(), isFalse);
      expect(await service.getDownloadedInstallerPath(update), isNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(AppUpdateService.status.value.downloading, isFalse);
    },
    skip: !Platform.isWindows,
  );
}
