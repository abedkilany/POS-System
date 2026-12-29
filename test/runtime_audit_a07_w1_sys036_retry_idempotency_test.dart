import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A07-W1-14 replaying identical increment SQL applies it twice without intent identity',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'r17-a07-w1-sql-replay-',
      );
      final file = File('${directory.path}/isolated.sqlite');
      VentioDriftDatabase? database;
      addTearDown(() async {
        if (database != null &&
            identical(SqliteMigrationManager.database, database)) {
          await SqliteMigrationManager.shutdown(maxAttempts: 1);
        } else {
          await database?.close();
        }
        await directory.delete(recursive: true);
      });

      final initialDatabase = VentioDriftDatabase(NativeDatabase(file));
      database = initialDatabase;
      await initialDatabase.initializeFoundation();
      await initialDatabase.customStatement(
        'CREATE TABLE retry_fixture (id INTEGER PRIMARY KEY, counter INTEGER NOT NULL)',
      );
      await initialDatabase.customStatement(
        'INSERT INTO retry_fixture (id, counter) VALUES (1, 0)',
      );
      SqliteMigrationManager.useDatabaseForTesting(initialDatabase);

      const sameIntent =
          'UPDATE retry_fixture SET counter = counter + 1 WHERE id = 1';
      await DatabaseSqlEditorService.runScript(sameIntent, allowWrites: true);
      await DatabaseSqlEditorService.runScript(sameIntent, allowWrites: true);

      final afterReplay = await initialDatabase.customSelect(
        'SELECT counter FROM retry_fixture WHERE id = 1',
      ).getSingle();
      expect(afterReplay.read<int>('counter'), 2);

      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      database = null;
      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final persisted = await reopened.customSelect(
          'SELECT counter FROM retry_fixture WHERE id = 1',
        ).getSingle();
        expect(persisted.read<int>('counter'), 2);
      } finally {
        await reopened.close();
      }
    },
  );
}
