import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected-row JSON and audit roll back together when audit insert fails',
      () async {
    await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final db = SqliteMigrationManager.database!;
    const key = 'r17_a07_w2_13_rows_v1';
    const beforeJson = '[{"id":"keep"},{"id":"delete"}]';
    const afterJson = '[{"id":"keep"}]';
    await LocalDatabaseService.setString(key, beforeJson);
    await db.customStatement('''
      CREATE TRIGGER r17_a07_w2_13_reject_database_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.entity_type = 'database'
        AND NEW.entity_id = 'r17_a07_w2_13_rows_v1'
        AND NEW.action = 'raw_write'
      BEGIN
        SELECT RAISE(ABORT, 'injected database audit failure');
      END;
      ''');

    Future<void> writeRows(String value) => LocalDatabaseService.setStringWithAudit(
          key: key,
          value: value,
          entityId: key,
          action: 'raw_write',
          summary: 'Database maintenance mutation',
          details: 'key=$key',
          userId: 'r17-a07-w2-13-user',
          userName: 'R17 witness',
          storeId: 'r17-store',
          branchId: 'r17-branch',
          sessionId: 'r17-session',
          traceId: 'r17-trace',
          deviceId: 'r17-device',
          sourceModule: 'database',
        );

    await expectLater(writeRows(afterJson), throwsA(anything));
    final afterFailure = await db.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    final auditAfterFailure = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_type = 'database' AND entity_id = ? AND action = 'raw_write'",
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    expect(afterFailure.read<String>('value'), beforeJson);
    expect(auditAfterFailure.read<int>('count'), 0);
    expect(LocalDatabaseService.getString(key), beforeJson);

    await db.customStatement(
        'DROP TRIGGER r17_a07_w2_13_reject_database_audit');
    await writeRows(afterJson);
    final afterRetry = await db.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    final auditAfterRetry = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_type = 'database' AND entity_id = ? AND action = 'raw_write'",
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    expect(jsonDecode(afterRetry.read<String>('value')), <Object?>[
      <String, Object?>{'id': 'keep'},
    ]);
    expect(auditAfterRetry.read<int>('count'), 1);
  });
}
