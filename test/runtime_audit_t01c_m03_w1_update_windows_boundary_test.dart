import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unsupported platform cannot fetch or download a Windows update', () async {
    final requests = <http.Request>[];
    final service = AppUpdateService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );

    expect(service.isSupported, isFalse, reason: 'this check is non-Windows');
    expect(await service.fetchLatest(), isNull);
    await expectLater(
      service.downloadUpdate(
        const AppUpdateInfo(
          version: '99.0.0',
          build: 99,
          windowsUrl: 'https://updates.invalid/VentioSetup.exe',
        ),
      ),
      throwsUnsupportedError,
    );
    expect(requests, isEmpty);
  }, skip: Platform.isWindows);
}
