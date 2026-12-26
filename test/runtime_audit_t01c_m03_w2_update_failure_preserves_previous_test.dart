import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-002 failed newer download preserves the prior installer record',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requestCompleted = Completer<void>();
    server.listen((request) async {
      if (request.uri.path == '/prior-installer.exe') {
        request.response.statusCode = HttpStatus.ok;
        request.response.add(<int>[77, 48, 51, 45, 79, 76, 68]);
      } else {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        request.response.write('M03 injected newer-release failure');
      }
      await request.response.close();
      if (request.uri.path == '/newer-installer.exe' &&
          !requestCompleted.isCompleted) {
        requestCompleted.complete();
      }
    });

    final service = AppUpdateService();
    AppUpdateService.status.value = const AppUpdateUiState();
    final failedFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}newer-installer.exe',
    );
    final prior = AppUpdateInfo(
      version: '99.0.0',
      build: 9901,
      windowsUrl: 'http://127.0.0.1:${server.port}/prior-installer.exe',
      sizeBytes: 7,
    );
    final newer = AppUpdateInfo(
      version: '99.0.1',
      build: 9902,
      windowsUrl: 'http://127.0.0.1:${server.port}/newer-installer.exe',
      sizeBytes: 1024,
    );
    final priorPath = await service.downloadUpdate(prior);
    final priorFile = File(priorPath);
    addTearDown(() async {
      await service.clearDownloadedUpdate();
      if (await priorFile.exists()) await priorFile.delete();
      if (await failedFile.exists()) await failedFile.delete();
      AppUpdateService.status.value = const AppUpdateUiState();
    });
    final priorBytes = await priorFile.readAsBytes();

    await expectLater(
      service.downloadUpdate(newer),
      throwsA(isA<StateError>()),
    );
    await requestCompleted.future.timeout(const Duration(seconds: 5));

    // The failed target is opened before the response is checked. Read it
    // independently to document the zero-byte artifact left by the 503 path.
    expect(await failedFile.exists(), isTrue);
    expect(await failedFile.length(), 0);
    expect(await priorFile.exists(), isTrue);
    expect(await priorFile.readAsBytes(), priorBytes);
    expect(await service.getDownloadedInstallerPath(prior), priorPath);
  }, skip: !Platform.isWindows);
}
