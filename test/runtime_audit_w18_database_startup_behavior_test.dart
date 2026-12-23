import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_database_connection.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

const MethodChannel _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startup fails closed on corrupt SQLite and concurrent retry initializes once',
      () async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async {
      switch (call.method) {
        case 'read':
          return null;
        case 'readAll':
          return <String, String>{};
        case 'containsKey':
          return false;
        default:
          return null;
      }
    });
    await LocalDatabaseService.resetForTesting();
    final directoryPath = await getVentioSqliteDirectoryPath();
    final directory = Directory(directoryPath);
    final databaseFile = File('$directoryPath${Platform.pathSeparator}ventio.sqlite');
    try {
      await directory.create(recursive: true);
      await databaseFile.writeAsString('not a SQLite database');

      final failed = await Future.wait<Object>([
        LocalDatabaseService.initialize().then<Object>((_) => 'unexpected success')
            .catchError((Object error) => error),
        LocalDatabaseService.initialize().then<Object>((_) => 'unexpected success')
            .catchError((Object error) => error),
      ]);
      expect(failed, hasLength(2));
      expect(failed.every((result) => result is StateError), isTrue);
      expect(LocalDatabaseService.isSqliteAuthoritative, isFalse);
      expect(SqliteMigrationManager.database, isNull);
      expect(await databaseFile.readAsString(), 'not a SQLite database');

      await databaseFile.delete();
      final recovered = await Future.wait<void>(<Future<void>>[
        LocalDatabaseService.initialize(),
        LocalDatabaseService.initialize(),
        LocalDatabaseService.initialize(),
      ]);
      expect(recovered, hasLength(3));
      expect(LocalDatabaseService.isSqliteAuthoritative, isTrue);
      expect(SqliteMigrationManager.database, isNotNull);
      final freshRuns = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS runCount FROM migration_runs "
        "WHERE id LIKE 'fresh_%' AND status = 'completed'",
      ).getSingle();
      expect(freshRuns.data['runCount'], 1);
    } finally {
      await LocalDatabaseService.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_secureStorageChannel, null);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  });
}
