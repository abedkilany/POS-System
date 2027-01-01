import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/services/app_logging_service.dart';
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
    const actor = SqlEditorAuditContext(
      entityId: 'audit_fixture', userId: 'operator', userName: 'Operator',
      storeId: 'store', branchId: 'branch', deviceId: 'device',
    );
    Future<void> write(String id, {String? previous, String script = sql,
        String owner = scope, bool Function()? authorized}) async {
      await DatabaseSqlEditorService.runScript(script, allowWrites: true,
          intent: id, scope: owner, expectedPrevious: previous,
          authorized: authorized ?? (() => true), auditContext: actor);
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
      final audits = await db.customSelect(
        "SELECT * FROM audit_logs WHERE action='sql_write' ORDER BY rowid").get();
      expect(audits, hasLength(count));
      for (var i = 0; i < count; i++) {
        final id = receipts[i].read<String>('intent');
        expect(audits[i].read<String>('details'), 'operationId=$id;statementCount=1');
        expect(audits[i].read<String>('entity_id'), 'audit_fixture');
        expect(audits[i].read<String>('user_id'), 'operator');
        expect(audits[i].read<String>('store_id'), 'store');
        expect(audits[i].read<String>('branch_id'), 'branch');
        expect(audits[i].read<String>('device_id'), 'device');
      }
      expect((await AuditLogger.verifyIntegrity()).ok, isTrue);
    }
    try {
      await Future.wait(<Future<void>>[write('first'), write('first')]);
      await check('before!', 1); // Concurrent copies must commit only once.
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

      // Inject a failure in the same audit table used by the mounted editor.
      // The business UPDATE and its newly inserted receipt must both roll back.
      await db.customStatement("""
        CREATE TRIGGER fixture_reject_sql_audit
        BEFORE INSERT ON audit_logs
        WHEN NEW.action = 'sql_write'
        BEGIN SELECT RAISE(ABORT, 'fixture audit failure'); END
      """);
      await expectLater(write('second', previous: 'first'), throwsA(anything));
      await check('before!', 1);
      expect(await DatabaseSqlEditorService.latestIntent(sql, scope), 'first');
      await db.customStatement('DROP TRIGGER fixture_reject_sql_audit');

      var scopeChecks = 0;
      await expectLater(
          write('second', previous: 'first', authorized: () => ++scopeChecks < 3),
          throwsStateError);
      await check('before!', 1);
      expect(await DatabaseSqlEditorService.latestIntent(sql, scope), 'first');

      // The same failed intent can commit once after the audit/authorization
      // failure is cleared, and a fresh process must never append it twice.
      await write('second', previous: 'first');
      await check('before!!', 2);
      await _closeIsolatedDatabase(db);
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      final replay = await DatabaseSqlEditorService.latestIntent(sql, scope);
      expect(replay, 'second');
      await write(replay!);
      await check('before!!', 2);
      // An explicit corrective write has its own verified preimage and audit.
      await write('correction', script: "UPDATE audit_fixture SET label='before' WHERE id=1");
      await check('before', 3);
      final correctedReceipt = await db.customSelect(
          "SELECT image FROM sql_editor_receipts_v1 WHERE intent='correction'").getSingle();
      expect((jsonDecode(correctedReceipt.read<String>('image')) as Map)
          ['audit_fixture']['rows'], contains({'id': 1, 'label': 'before!!'}));
    } finally {
      await _closeIsolatedDatabase(db);
      await dir.delete(recursive: true);
    }
  });
}
