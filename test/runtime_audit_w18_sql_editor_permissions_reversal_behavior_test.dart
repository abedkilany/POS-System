import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openDatabase(File file) async {
  final db = VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  await db.customStatement(
    'CREATE TABLE audit_permission_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
  );
  await db.customStatement(
    "INSERT INTO audit_permission_fixture (id, value) VALUES (1, 'original'), (2, 'untouched')",
  );
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('write mode still blocks schema destruction and leaves table readable',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_sql_acl_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openDatabase(file);
      await expectLater(
        DatabaseSqlEditorService.runScript(
          'DROP TABLE audit_permission_fixture',
          allowWrites: true,
        ),
        throwsArgumentError,
      );
      final row = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 1',
      ).getSingle();
      expect(row.data['value'], 'original');
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      } else {
        await db?.close();
      }
      await directory.delete(recursive: true);
    }
  });

  test('a corrective SQL write reverses its prior row edit durably', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_sql_reverse_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openDatabase(file);
      await DatabaseSqlEditorService.runScript(
        "UPDATE audit_permission_fixture SET value = 'temporary' WHERE id = 1",
        allowWrites: true,
      );
      await DatabaseSqlEditorService.runScript(
        "UPDATE audit_permission_fixture SET value = 'original' WHERE id = 1",
        allowWrites: true,
      );
      final restored = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 1',
      ).getSingle();
      final unrelated = await db.customSelect(
        'SELECT value FROM audit_permission_fixture WHERE id = 2',
      ).getSingle();
      expect(restored.data['value'], 'original');
      expect(unrelated.data['value'], 'untouched');

      await SqliteMigrationManager.shutdown(maxAttempts: 1);
      db = null;
      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final afterRestart = await reopened.customSelect(
          'SELECT value FROM audit_permission_fixture WHERE id = 1',
        ).getSingle();
        expect(afterRestart.data['value'], 'original');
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
