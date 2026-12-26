import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 retrying the same Windows update reuses one local artifact path',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const bytes = <int>[77, 48, 51, 45, 82, 69, 84, 82, 89];
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });

      final fileName =
          'm03-retry-idempotency-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9903,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: bytes.length,
      );
      final service = AppUpdateService();
      addTearDown(() async {
        await service.clearDownloadedUpdate();
        if (await artifact.exists()) await artifact.delete();
      });

      final firstPath = await service.downloadUpdate(update);
      final firstBytes = await artifact.readAsBytes();
      final retryPath = await service.downloadUpdate(update);
      final retryBytes = await artifact.readAsBytes();
      final reopenedPath = await service.getDownloadedInstallerPath(update);

      expect(requests, 2);
      expect(firstPath, artifact.path);
      expect(retryPath, firstPath);
      expect(reopenedPath, firstPath);
      expect(firstBytes, bytes);
      expect(retryBytes, bytes);
      expect(artifact.existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
