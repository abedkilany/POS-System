import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unknown-table query fails without damaging the database or later reads',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_query_recovery_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await db.customStatement(
        'CREATE TABLE query_recovery_fixture (id INTEGER PRIMARY KEY, value TEXT NOT NULL)',
      );
      await db.customStatement(
        "INSERT INTO query_recovery_fixture (id, value) VALUES (1, 'must-survive')",
      );
      SqliteMigrationManager.useDatabaseForTesting(db);

      await expectLater(
        DatabaseSqlEditorService.runScript(
          'SELECT value FROM missing_query_fixture',
          allowWrites: false,
        ),
        throwsA(anything),
      );

      final recoveredView = await DatabaseSqlEditorService.runScript(
        'SELECT value FROM query_recovery_fixture WHERE id = 1',
        allowWrites: false,
      );
      expect(recoveredView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'value': 'must-survive'},
      ]);
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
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
