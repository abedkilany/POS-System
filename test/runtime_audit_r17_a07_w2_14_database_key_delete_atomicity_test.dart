import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected key and delete audit roll back together after audit failure',
      () async {
    await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final db = SqliteMigrationManager.database!;
    const key = 'r17_a07_w2_14_delete_fixture_v1';
    const value = '{"retained":"until commit"}';
    await LocalDatabaseService.setString(key, value);
    await db.customStatement('''
      CREATE TRIGGER r17_a07_w2_14_reject_database_audit
      BEFORE INSERT ON audit_logs
      WHEN NEW.entity_type = 'database'
        AND NEW.entity_id = 'r17_a07_w2_14_delete_fixture_v1'
        AND NEW.action = 'delete_key'
      BEGIN
        SELECT RAISE(ABORT, 'injected database key-delete audit failure');
      END;
      ''');

    Future<void> deleteKey() => LocalDatabaseService.deleteStringWithAudit(
          key: key,
          entityId: key,
          action: 'delete_key',
          summary: 'Database maintenance mutation',
          details: 'key=$key',
          userId: 'r17-a07-w2-14-user',
          userName: 'R17 witness',
          storeId: 'r17-store',
          branchId: 'r17-branch',
          sessionId: 'r17-session',
          traceId: 'r17-trace',
          deviceId: 'r17-device',
          sourceModule: 'database',
        );

    await expectLater(deleteKey(), throwsA(anything));
    final afterFailure = await db.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    final auditAfterFailure = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_type = 'database' AND entity_id = ? AND action = 'delete_key'",
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    expect(afterFailure.read<String>('value'), value);
    expect(auditAfterFailure.read<int>('count'), 0);
    expect(LocalDatabaseService.getString(key), value);

    await db.customStatement(
        'DROP TRIGGER r17_a07_w2_14_reject_database_audit');
    await deleteKey();
    final settingAfterRetry = await db.customSelect(
      'SELECT COUNT(*) AS count FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    final auditAfterRetry = await db.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_type = 'database' AND entity_id = ? AND action = 'delete_key'",
      variables: <Variable<Object>>[Variable<String>(key)],
    ).getSingle();
    expect(settingAfterRetry.read<int>('count'), 0);
    expect(auditAfterRetry.read<int>('count'), 1);
    expect(LocalDatabaseService.getString(key), isNull);
  });
}
