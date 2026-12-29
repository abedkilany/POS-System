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
    'R17-A07-W1-11 same-release startup check retry reuses one verified installer record',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final directory = await Directory.systemTemp.createTemp(
        'r17-a07-w1-update-retry-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final installer = File('${directory.path}/ventio-99.1.0.exe');
      final bytes = utf8.encode('single verified installer');
      await installer.writeAsBytes(bytes, flush: true);
      final digest = sha256.convert(bytes).toString();
      const recordKey = 'ventio_update_download_record_v1';
      final originalRecord = jsonEncode(<String, Object?>{
        'version': '99.1.0',
        'build': 9910,
        'installerPath': installer.path,
        'sha256': digest,
        'downloadedAt': '2026-01-01T00:00:00.000Z',
      });
      await LocalDatabaseService.setString(recordKey, originalRecord);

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

      final firstCheck = await service.checkForUpdate();
      final firstPath = AppUpdateService.status.value.downloadedInstallerPath;
      final retryCheck = await service.checkForUpdate();
      final retryPath = AppUpdateService.status.value.downloadedInstallerPath;

      expect(service.isSupported, isTrue);
      expect(firstCheck?.displayVersion, '99.1.0+9910');
      expect(retryCheck?.displayVersion, firstCheck?.displayVersion);
      expect(firstPath, installer.path);
      expect(retryPath, firstPath);
      expect(await installer.readAsBytes(), bytes);
      final savedRows = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(recordKey)],
      ).get();
      expect(savedRows, hasLength(1));
      expect(savedRows.single.read<String>('value'), originalRecord);
      expect(requests, hasLength(2));
      expect(requests.every((request) => request.method == 'GET'), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
