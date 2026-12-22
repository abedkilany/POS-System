import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openFixture(File file, String marker) async {
  final db = VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  await db.customStatement(
    'CREATE TABLE isolation_fixture (id INTEGER PRIMARY KEY, marker TEXT NOT NULL)',
  );
  await db.customStatement(
    'INSERT INTO isolation_fixture (id, marker) VALUES (1, ?)',
    variables: [Variable<String>(marker)],
  );
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SQL views read only the currently attached isolated SQLite file',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_db_isolation_');
    final firstFile = File('${directory.path}/database-one.sqlite');
    final secondFile = File('${directory.path}/database-two.sqlite');
    VentioDriftDatabase? first;
    VentioDriftDatabase? second;
    try {
      first = await _openFixture(firstFile, 'database-one-marker');
      second = await _openFixture(secondFile, 'database-two-marker');

      SqliteMigrationManager.useDatabaseForTesting(first);
      final firstView = await DatabaseSqlEditorService.runScript(
        'SELECT marker FROM isolation_fixture WHERE id = 1',
        allowWrites: false,
      );
      expect(firstView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'marker': 'database-one-marker'},
      ]);

      SqliteMigrationManager.useDatabaseForTesting(second);
      final secondView = await DatabaseSqlEditorService.runScript(
        'SELECT marker FROM isolation_fixture WHERE id = 1',
        allowWrites: false,
      );
      expect(secondView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'marker': 'database-two-marker'},
      ]);

      final stillFirst = await first.customSelect(
        'SELECT marker FROM isolation_fixture WHERE id = 1',
      ).getSingle();
      expect(stillFirst.data['marker'], 'database-one-marker');
      expect(await firstFile.exists(), isTrue);
      expect(await secondFile.exists(), isTrue);
    } finally {
      if (identical(SqliteMigrationManager.database, second)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
        second = null;
      }
      if (first != null) await first.close();
      if (second != null) await second.close();
      await directory.delete(recursive: true);
    }
  });
}
