import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 update check after store reopen restores the matching installer record',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'm03-update-check-restart-',
      );
      addTearDown(() => root.delete(recursive: true));
      final databaseFile = File(
        '${root.path}${Platform.pathSeparator}store.sqlite',
      );
      final installer = File(
        '${root.path}${Platform.pathSeparator}m03-check-restart.exe',
      );
      await installer.writeAsBytes(const <int>[77, 48, 51, 45, 85, 80, 68]);
      const version = '99.0.0';
      const build = 9912;
      const digest = 'aabbcc';
      const installerUrl = 'https://updates.invalid/m03-check-restart.exe';
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      addTearDown(fixture.close);
      await LocalDatabaseService.setString(
        'ventio_update_download_record_v1',
        jsonEncode(<String, Object?>{
          'version': version,
          'build': build,
          'installerPath': installer.path,
          'sha256': digest,
          'downloadedAt': DateTime.utc(2026, 8, 1).toIso8601String(),
        }),
      );

      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secureValues,
      );
      var manifestReads = 0;
      final service = AppUpdateService(
        client: MockClient((request) async {
          manifestReads++;
          return http.Response(
            jsonEncode(<String, Object?>{
              'version': version,
              'build': build,
              'windows': <String, Object?>{
                'url': installerUrl,
                'sha256': digest,
                'size': 7,
              },
            }),
            200,
          );
        }),
      );
      AppUpdateService.status.value = const AppUpdateUiState();
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });

      final update = await service.checkForUpdate();
      final rawRecordRow = await fixture.database.customSelect(
        'SELECT value FROM local_key_values '
        'WHERE key = \'ventio_update_download_record_v1\'',
      ).getSingle();
      final rawRecord = jsonDecode(rawRecordRow.read<String>('value'))
          as Map<String, dynamic>;

      expect(manifestReads, 1);
      expect(update?.version, version);
      expect(update?.build, build);
      expect(AppUpdateService.status.value.downloadedInstallerPath, installer.path);
      expect(rawRecord['version'], version);
      expect(rawRecord['build'], build);
      expect(rawRecord['installerPath'], installer.path);
      expect(rawRecord['sha256'], digest);
      expect(DateTime.tryParse(rawRecord['downloadedAt'] as String), isNotNull);
      expect(await service.getDownloadedInstallerPath(update!), installer.path);
      expect(await installer.readAsBytes(), const <int>[77, 48, 51, 45, 85, 80, 68]);
    },
    skip: !Platform.isWindows,
  );
}
