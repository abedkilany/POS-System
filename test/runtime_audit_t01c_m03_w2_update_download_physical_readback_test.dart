import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 update download writes installer bytes and an independently readable record',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const bytes = <int>[77, 48, 51, 45, 80, 72, 89, 83, 73, 67, 65, 76];
      var requests = 0;
      server.listen((request) async {
        requests++;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = bytes.length;
        request.response.add(bytes);
        await request.response.close();
      });

      final fileName =
          'm03-physical-readback-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9908,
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

      final path = await service.downloadUpdate(update);
      final recordRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values '
        'WHERE key = \'ventio_update_download_record_v1\'',
      ).getSingle();
      final record = jsonDecode(recordRow.read<String>('value'))
          as Map<String, dynamic>;

      expect(requests, 1);
      expect(path, artifact.path);
      expect(await artifact.readAsBytes(), bytes);
      expect(record['version'], update.version);
      expect(record['build'], update.build);
      expect(record['installerPath'], artifact.path);
      expect(record['sha256'], update.sha256);
      expect(DateTime.tryParse(record['downloadedAt'] as String), isNotNull);
    },
    skip: !Platform.isWindows,
  );
}
