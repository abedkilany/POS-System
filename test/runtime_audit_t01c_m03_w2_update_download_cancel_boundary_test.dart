import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 cancelled Windows update leaves no registered installer path',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstChunkSent = Completer<void>();
      final releaseServer = Completer<void>();
      final serverFinished = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 1024;
        request.response.add(List<int>.filled(64, 77));
        await request.response.flush();
        if (!firstChunkSent.isCompleted) firstChunkSent.complete();
        await releaseServer.future;
        try {
          request.response.add(List<int>.filled(960, 48));
          await request.response.close();
        } on Object {
          // Cancellation may close the client socket before the held response.
        } finally {
          if (!serverFinished.isCompleted) serverFinished.complete();
        }
      });

      final fileName =
          'm03-cancel-boundary-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9906,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: 1024,
      );
      final service = AppUpdateService();
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() async {
        if (!releaseServer.isCompleted) releaseServer.complete();
        await service.clearDownloadedUpdate();
        if (await artifact.exists()) await artifact.delete();
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      void Function()? cancelDownload;
      final firstProgress = Completer<void>();
      final download = service.downloadUpdate(
        update,
        onProgress: (progress) {
          if (progress > 0 && !firstProgress.isCompleted) {
            firstProgress.complete();
          }
        },
        registerCancel: (cancel) => cancelDownload = cancel,
      );
      await firstChunkSent.future.timeout(const Duration(seconds: 5));
      await firstProgress.future.timeout(const Duration(seconds: 5));
      expect(cancelDownload, isNotNull);
      expect(artifact.existsSync(), isTrue);

      cancelDownload!();
      await expectLater(download, throwsA(isA<StateError>()));
      expect(requests, 1);
      expect(artifact.existsSync(), isTrue);
      expect(artifact.lengthSync(), lessThan(1024));
      expect(await service.getDownloadedInstallerPath(update), isNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);

      releaseServer.complete();
      await serverFinished.future.timeout(const Duration(seconds: 5));
    },
    skip: !Platform.isWindows,
  );
}
