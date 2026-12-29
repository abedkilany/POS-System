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
    'R17-A07-W1-07 incomplete update manifest is rejected without a saved artifact',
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

      await expectLater(
        service.checkForUpdate(),
        throwsA(isA<StateError>()),
      );

      expect(service.isSupported, isTrue);
      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/releases/latest.json');
      expect(AppUpdateService.status.value.latest, isNull);
      expect(AppUpdateService.status.value.checking, isFalse);
      expect(AppUpdateService.status.value.lastError, isNotEmpty);
      final savedRecords = await fixture.database.customSelect(
        "SELECT key FROM local_key_values WHERE key = "
        "'ventio_update_download_record_v1'",
      ).get();
      expect(savedRecords, isEmpty);
    },
    skip: !Platform.isWindows,
  );
}
