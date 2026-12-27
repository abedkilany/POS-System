import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Set<String> _attempts() => Directory.systemTemp.listSync()
    .whereType<Directory>()
    .where((dir) => dir.path.split(Platform.pathSeparator).last
        .startsWith('ventio-update-'))
    .map((dir) => dir.path)
    .toSet();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUX-034 rejected or uncommitted installer leaves no attempt artifact', () async {
    final fixture = await M03Fixture.open();
    final service = AppUpdateService();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    addTearDown(() => AppUpdateService.status.value = const AppUpdateUiState());
    const recordKey = 'ventio_update_download_record_v1';
    final payload = <int>[1, 2, 3, 4, 5];
    var reject = true;
    server.listen((request) async {
      request.response.statusCode = reject
          ? HttpStatus.serviceUnavailable
          : HttpStatus.ok;
      request.response.contentLength = payload.length;
      request.response.add(payload);
      await request.response.close();
    });
    final update = AppUpdateInfo(
      version: '99.0.0', build: 9903,
      windowsUrl: 'http://127.0.0.1:${server.port}/r9-test.exe',
      sizeBytes: payload.length, sha256: sha256.convert(payload).toString(),
    );
    final before = _attempts();
    Future<void> expectNoAttempt() async {
      expect(_attempts(), before);
      expect(AppUpdateService.status.value.downloading, isFalse);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      final rows = await fixture.database.customSelect(
        "SELECT key FROM local_key_values WHERE key = '$recordKey'",
      ).get();
      expect(rows, isEmpty);
    }

    await expectLater(service.downloadUpdate(update),
        throwsA(predicate<Object>((error) => error.toString().contains('503'))));
    await expectNoAttempt();

    reject = false;
    final badHash = AppUpdateInfo(
      version: update.version, build: update.build,
      windowsUrl: update.windowsUrl, sizeBytes: payload.length,
      sha256: sha256.convert(<int>[0]).toString(),
    );
    await expectLater(service.downloadUpdate(badHash),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('integrity verification'))));
    await expectNoAttempt();

    await fixture.database.customStatement('''
      CREATE TRIGGER r9_abort_update_record BEFORE INSERT ON local_key_values
      WHEN NEW.key = '$recordKey'
      BEGIN SELECT RAISE(ABORT, 'R9 update record fault'); END
    ''');
    await expectLater(service.downloadUpdate(update),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('R9 update record fault'))));
    await expectNoAttempt();
    await fixture.database.customStatement('DROP TRIGGER r9_abort_update_record');

    final path = await service.downloadUpdate(update);
    final file = File(path);
    addTearDown(() async {
      if (await file.parent.exists()) await file.parent.delete(recursive: true);
    });
    expect(await file.readAsBytes(), payload);
    expect(file.path.endsWith('.exe'), isTrue);
    expect(await service.getDownloadedInstallerPath(update), path);
    expect(AppUpdateService.status.value.downloadedInstallerPath, path);
    expect(_attempts().difference(before), {file.parent.path});
  }, skip: !Platform.isWindows);
}
