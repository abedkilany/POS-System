import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-032 Client cannot create a manual Google Drive backup',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    addTearDown(fixture.close);
    await GoogleDriveBackupService.saveSettings(
      GoogleDriveBackupSettings(
        enabled: true,
        clientId: 'm03-drive-client',
        clientSecret: '',
        folderId: 'm03-drive-root',
        refreshToken: '',
        accessToken: 'm03-drive-access',
        accessTokenExpiresAt: DateTime.utc(2099),
        dailyCount: 7,
        weeklyCount: 4,
        monthlyCount: 3,
      ),
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });

    await http.runWithClient(
      () => expectLater(
        GoogleDriveBackupService.createBackupNow(
          fixture.store,
          reason: 'manual',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('only available on the Host device'),
          ),
        ),
      ),
      () => client,
    );

    expect(requests, isEmpty);
    expect(GoogleDriveBackupService.lastSuccessAt(), isNull);
  });
}
