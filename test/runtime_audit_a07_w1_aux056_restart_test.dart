import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A07-W1-10 update record and installer survive fresh database and service reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'r17-a07-w1-update-restart-',
      );
      final databaseFile = File('${directory.path}/ventio.sqlite');
      final installer = File('${directory.path}/ventio-99.1.0.exe');
      final bytes = utf8.encode('persisted installer bytes');
      await installer.writeAsBytes(bytes, flush: true);
      final digest = sha256.convert(bytes).toString();
      const recordKey = 'ventio_update_download_record_v1';
      late VentioDriftDatabase database;
      addTearDown(() async {
        await LocalDatabaseService.resetForTesting();
        await database.close();
        await directory.delete(recursive: true);
      });

      await LocalDatabaseService.resetForTesting();
      database = VentioDriftDatabase(NativeDatabase(databaseFile));
      await database.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);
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
      await LocalDatabaseService.flushPendingWrites();

      await LocalDatabaseService.resetForTesting();
      await database.close();
      database = VentioDriftDatabase(NativeDatabase(databaseFile));
      await database.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);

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
      final storedRecord = await database.customSelect(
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
