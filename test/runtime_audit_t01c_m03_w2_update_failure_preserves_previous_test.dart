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
        // A successful but short body fails after the service has created its
        // attempt-owned staging directory, exercising cleanup at the durable
        // artifact boundary rather than only the pre-download HTTP guard.
        request.response.statusCode = HttpStatus.ok;
        request.response.add(<int>[77, 48, 51, 45, 78, 69, 87]);
      }
      await request.response.close();
      if (request.uri.path == '/newer-installer.exe' &&
          !requestCompleted.isCompleted) {
        requestCompleted.complete();
      }
    });

    final service = AppUpdateService();
    AppUpdateService.status.value = const AppUpdateUiState();
    Future<Set<String>> updateAttemptDirectories() async {
      final prefix = '${Directory.systemTemp.path}${Platform.pathSeparator}ventio-update-';
      final result = <String>{};
      await for (final entry in Directory.systemTemp.list()) {
        if (entry is Directory && entry.path.startsWith(prefix)) {
          result.add(entry.path);
        }
      }
      return result;
    }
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
      AppUpdateService.status.value = const AppUpdateUiState();
    });
    final priorBytes = await priorFile.readAsBytes();
    final attemptsBefore = await updateAttemptDirectories();

    await expectLater(
      service.downloadUpdate(newer),
      throwsA(isA<StateError>()),
    );
    await requestCompleted.future.timeout(const Duration(seconds: 5));

    // The invalid post-download body owns a temporary directory, which must be
    // removed before the failed call returns. The failed release is never
    // registered while the earlier release remains independently readable.
    expect(await updateAttemptDirectories(), attemptsBefore);
    expect(await priorFile.exists(), isTrue);
    expect(await priorFile.readAsBytes(), priorBytes);
    expect(await service.getDownloadedInstallerPath(prior), priorPath);
    expect(await service.getDownloadedInstallerPath(newer), isNull);
  }, skip: !Platform.isWindows);
}
