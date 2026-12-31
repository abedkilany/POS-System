import 'dart:convert';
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

  test('SYS-036 replay after lost response preserves one write and its preimage', () async {
    final dir = await Directory.systemTemp.createTemp('sys036-intent-');
    final file = File('${dir.path}/editor.sqlite');
    var db = await _openIsolatedDatabase(file);
    const sql = "UPDATE audit_fixture SET label=label || '!' WHERE id=1";
    const scope = 'store/branch/epoch/device/operator';
    Future<void> write(String id, {String? previous, String script = sql,
        String owner = scope}) async {
      await DatabaseSqlEditorService.runScript(script, allowWrites: true,
          intent: id, scope: owner, expectedPrevious: previous, authorized: () => true);
    }
    Future<void> check(String label, int count) async {
      final rows = await db.customSelect('SELECT * FROM audit_fixture ORDER BY id').get();
      expect(rows.map((r) => r.read<String>('label')).toList(), [label, 'untouched']);
      final receipts = await db.customSelect(
          'SELECT * FROM sql_editor_receipts_v1 ORDER BY rowid').get();
      expect(receipts, hasLength(count));
      final image = jsonDecode(receipts.first.read<String>('image')) as Map;
      expect(image.keys.toList(), ['audit_fixture']);
      expect(image['audit_fixture']['rows'], contains({'id': 1, 'label': 'before'}));
    }
    try {
      await write('first'); // Discard the response, then restart.
      await _closeIsolatedDatabase(db);
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      final prior = await DatabaseSqlEditorService.latestIntent(sql, scope);
      expect(prior, 'first');
      await write(prior!);
      await check('before!', 1);
      await expectLater(write('first', owner: 'other'), throwsStateError);
      await expectLater(write('first', script: 'DELETE FROM audit_fixture'), throwsStateError);
      await expectLater(write('stale'), throwsStateError);
      await expectLater(write('failure', script:
          "$sql; INSERT INTO audit_fixture VALUES (1,'duplicate')"), throwsA(anything));
      await check('before!', 1);
      await write('second', previous: 'first');
      await check('before!!', 2);
    } finally {
      await _closeIsolatedDatabase(db);
      await dir.delete(recursive: true);
    }
  });
}
