import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openIsolatedDatabase(File file) async {
  final db = VentioDriftDatabase(NativeDatabase(file));
  await db.initializeFoundation();
  await db.customStatement(
    'CREATE TABLE audit_fixture (id INTEGER PRIMARY KEY, label TEXT NOT NULL)',
  );
  await db.customStatement(
    "INSERT INTO audit_fixture (id, label) VALUES (1, 'before'), (2, 'untouched')",
  );
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<void> _closeIsolatedDatabase(VentioDriftDatabase db) async {
  if (identical(SqliteMigrationManager.database, db)) {
    await SqliteMigrationManager.shutdown(maxAttempts: 1);
  } else {
    await db.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('read mode returns persisted rows and rejects a write without changing data',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_read_');
    final file = File('${directory.path}/isolated.sqlite');
    late VentioDriftDatabase db;
    try {
      db = await _openIsolatedDatabase(file);

      final results = await DatabaseSqlEditorService.runScript(
        'SELECT id, label FROM audit_fixture ORDER BY id',
        allowWrites: false,
      );

      expect(results, hasLength(1));
      expect(results.single.isQuery, isTrue);
      expect(results.single.rows, <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'label': 'before'},
        <String, Object?>{'id': 2, 'label': 'untouched'},
      ]);
      await expectLater(
        DatabaseSqlEditorService.runScript(
          "UPDATE audit_fixture SET label = 'forbidden' WHERE id = 1",
          allowWrites: false,
        ),
        throwsArgumentError,
      );
      final unchanged = await db.customSelect(
        'SELECT label FROM audit_fixture WHERE id = 1',
      ).getSingle();
      expect(unchanged.data['label'], 'before');
    } finally {
      if (SqliteMigrationManager.database != null) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      }
      await directory.delete(recursive: true);
    }
  });

  test('write scripts roll back partial failure and successful retries survive reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_write_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openIsolatedDatabase(file);

      await expectLater(
        DatabaseSqlEditorService.runScript(
          "UPDATE audit_fixture SET label = 'partial' WHERE id = 1; "
          "UPDATE missing_fixture SET label = 'failure' WHERE id = 2",
          allowWrites: true,
        ),
        throwsA(anything),
      );
      final afterFailure = await db.customSelect(
        'SELECT label FROM audit_fixture WHERE id = 1',
      ).getSingle();
      expect(afterFailure.data['label'], 'before');

      const setSameValue =
          "UPDATE audit_fixture SET label = 'committed' WHERE id = 1";
      await DatabaseSqlEditorService.runScript(setSameValue, allowWrites: true);
      await DatabaseSqlEditorService.runScript(setSameValue, allowWrites: true);
      await _closeIsolatedDatabase(db);
      db = null;

      final reopened = VentioDriftDatabase(NativeDatabase(file));
      try {
        await reopened.initializeFoundation();
        final committed = await reopened.customSelect(
          'SELECT label FROM audit_fixture WHERE id = 1',
        ).getSingle();
        final untouched = await reopened.customSelect(
          'SELECT label FROM audit_fixture WHERE id = 2',
        ).getSingle();
        expect(committed.data['label'], 'committed');
        expect(untouched.data['label'], 'untouched');
      } finally {
        await reopened.close();
      }
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      }
      await directory.delete(recursive: true);
    }
  });

  test('concurrent write scripts preserve each committed increment', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_race_');
    final file = File('${directory.path}/isolated.sqlite');
    VentioDriftDatabase? db;
    try {
      db = await _openIsolatedDatabase(file);
      await db.customStatement(
        'ALTER TABLE audit_fixture ADD COLUMN counter INTEGER NOT NULL DEFAULT 0',
      );

      await Future.wait(<Future<List<SqlEditorResult>>>[
        DatabaseSqlEditorService.runScript(
          'UPDATE audit_fixture SET counter = counter + 1 WHERE id = 1',
          allowWrites: true,
        ),
        DatabaseSqlEditorService.runScript(
          'UPDATE audit_fixture SET counter = counter + 1 WHERE id = 1',
          allowWrites: true,
        ),
      ]);

      final row = await db.customSelect(
        'SELECT counter FROM audit_fixture WHERE id = 1',
      ).getSingle();
      expect(row.data['counter'], 2);
    } finally {
      if (db != null && identical(SqliteMigrationManager.database, db)) {
        await SqliteMigrationManager.shutdown(maxAttempts: 1);
      }
      await directory.delete(recursive: true);
    }
  });
}
