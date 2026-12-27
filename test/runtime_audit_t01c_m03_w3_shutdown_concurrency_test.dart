import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 overlapping graceful database shutdowns preserve committed data',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('m03-shutdown-concurrency-');
    final file = File('${directory.path}/store.sqlite');
    VentioDriftDatabase? database;
    try {
      database = VentioDriftDatabase(NativeDatabase(file));
      await database.initializeFoundation();
      await database.customStatement(
        'CREATE TABLE m03_shutdown_fixture '
        '(id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
      );
      await database.customStatement(
        'INSERT INTO m03_shutdown_fixture (id, value) VALUES (1, ?)',
        variables: <Variable<Object>>[const Variable<String>('committed-before-overlap')],
      );
      SqliteMigrationManager.useDatabaseForTesting(database);

      final outcomes = await Future.wait<Object?>([
        SqliteMigrationManager.shutdown(maxAttempts: 1),
        SqliteMigrationManager.shutdown(maxAttempts: 1),
      ].map((operation) async {
        try {
          await operation;
          return null;
        } on Object catch (error) {
          return error;
        }
      }));
      database = null;
      expect(outcomes, everyElement(isNull));
      expect(SqliteMigrationManager.database, isNull);
      expect(SqliteMigrationManager.isInitialized, isFalse);

      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final row = await reopened.customSelect(
          'SELECT value FROM m03_shutdown_fixture WHERE id = 1',
        ).getSingle();
        expect(row.read<String>('value'), 'committed-before-overlap');
      } finally {
        await reopened.close();
      }
    } finally {
      if (database != null &&
          identical(SqliteMigrationManager.database, database)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await database?.close();
      }
      await directory.delete(recursive: true);
    }
  });
}
