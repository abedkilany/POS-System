import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A07-W1-09 startup update check reads the exact saved record and installer bytes',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final directory = await Directory.systemTemp.createTemp(
        'r17-a07-w1-update-physical-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final installer = File('${directory.path}/ventio-99.1.0.exe');
      final bytes = utf8.encode('audited Windows installer fixture');
      await installer.writeAsBytes(bytes, flush: true);
      final digest = sha256.convert(bytes).toString();
      const recordKey = 'ventio_update_download_record_v1';
      await LocalDatabaseService.setString(
        recordKey,
        jsonEncode(<String, Object?>{
          'version': '99.1.0',
          'build': 9910,
          'installerPath': installer.path,
          'sha256': digest,
          'downloadedAt': '2026-01-01T00:00:00.000Z',
        }),
      );

      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '99.1.0',
            'build': 9910,
            'windows': <String, Object?>{
              'url': 'https://updates.example.invalid/ventio-99.1.0.exe',
              'sha256': digest,
              'size': bytes.length,
            },
          }),
          HttpStatus.ok,
        );
      });
      addTearDown(client.close);
      final service = AppUpdateService(client: client);
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      final update = await service.checkForUpdate();

      expect(service.isSupported, isTrue);
      expect(update?.displayVersion, '99.1.0+9910');
      expect(AppUpdateService.status.value.downloadedInstallerPath,
          installer.path);
      expect(await installer.readAsBytes(), bytes);
      final storedRecord = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(recordKey)],
      ).getSingle();
      expect(jsonDecode(storedRecord.read<String>('value')),
          containsPair('installerPath', installer.path));
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
    },
    skip: !Platform.isWindows,
  );
}
