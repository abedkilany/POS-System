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
      if (await priorFile.parent.exists()) {
        await priorFile.parent.delete(recursive: true);
      }
      AppUpdateService.status.value = const AppUpdateUiState();
    });
    final priorBytes = await priorFile.readAsBytes();
    Future<Map<String, String>> readDownloadRecord() async {
      final result = <String, String>{};
      for (final table in ['settings', 'local_key_values']) {
        final row = await fixture.database.customSelect(
          "SELECT value FROM $table WHERE key = 'ventio_update_download_record_v1'",
        ).getSingle();
        result[table] = row.read<String>('value');
      }
      return result;
    }
    final recordBefore = await readDownloadRecord();
    expect(recordBefore['settings'], recordBefore['local_key_values']);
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
    // Looking up a mismatched version would itself clear the saved record.
    // Compare both durable mirrors directly instead of invoking that mutator.
    expect(await readDownloadRecord(), recordBefore);
  }, skip: !Platform.isWindows);
}
