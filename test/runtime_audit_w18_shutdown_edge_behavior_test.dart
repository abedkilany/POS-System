import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openFixture(File file, String value) async {
  final db = VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  await db.customStatement(
    'CREATE TABLE shutdown_edge_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
  );
  await db.customStatement(
    'INSERT INTO shutdown_edge_fixture (id, value) VALUES (1, ?)',
    variables: [Variable<String>(value)],
  );
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('repeated graceful close is idempotent and keeps committed state',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_close_repeat_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openFixture(file, 'committed-once');
      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = null;
      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      expect(SqliteMigrationManager.database, isNull);
      expect(SqliteMigrationManager.isInitialized, isFalse);

      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final row = await reopened.customSelect(
          'SELECT value FROM shutdown_edge_fixture WHERE id = 1',
        ).getSingle();
        expect(row.data['value'], 'committed-once');
      } finally {
        await reopened.close();
      }
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await db?.close();
      }
      await directory.delete(recursive: true);
    }
  });

  test('zero checkpoint attempts still closes and leaves WAL state recoverable',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_close_zero_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openFixture(file, 'before-boundary');
      await db.customStatement(
        "UPDATE shutdown_edge_fixture SET value = 'committed-with-zero-attempts' WHERE id = 1",
      );
      await SqliteMigrationManager.shutdown(maxAttempts: 0);
      db = null;
      expect(SqliteMigrationManager.database, isNull);
      expect(SqliteMigrationManager.isInitialized, isFalse);

      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final row = await reopened.customSelect(
          'SELECT value FROM shutdown_edge_fixture WHERE id = 1',
        ).getSingle();
        expect(row.data['value'], 'committed-with-zero-attempts');
        final integrity = await reopened.customSelect(
          'PRAGMA integrity_check',
        ).getSingle();
        expect(integrity.data.values.single, 'ok');
      } finally {
        await reopened.close();
      }
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await db?.close();
      }
      await directory.delete(recursive: true);
    }
  });
}
