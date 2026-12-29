import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A07-W1-08 supported update check publishes a newer release without installing it',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '99.1.0',
            'build': 9910,
            'notes': <String>['Audit update fixture'],
            'windows': <String, Object?>{
              'url': 'https://updates.example.invalid/ventio-99.1.0.exe',
              'size': 4096,
            },
          }),
          HttpStatus.ok,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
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
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/releases/latest.json');
      expect(update?.displayVersion, '99.1.0+9910');
      expect(AppUpdateService.status.value.latest?.displayVersion,
          '99.1.0+9910');
      expect(AppUpdateService.status.value.checking, isFalse);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      final savedRecords = await fixture.database.customSelect(
        "SELECT key FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(savedRecords, isEmpty);
    },
    skip: !Platform.isWindows,
  );
}
