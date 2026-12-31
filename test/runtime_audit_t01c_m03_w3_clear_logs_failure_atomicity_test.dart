import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('M03 failed technical log clear leaves the durable log set unchanged', () async {
    final fixture = await M03Fixture.open();
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        'm03-clear-atomicity-target',
        '2026-02-01T00:00:00.000Z',
        'warning',
        'maintenance',
        'fixture',
        'Trigger target for atomic clear failure',
        0,
      ],
    );
    await AppLogger.flushPending();
    final beforeLogs = (await fixture.database.customSelect(
      'SELECT id, created_at, level, area, action, message, is_important '
      'FROM app_logs ORDER BY id',
    ).get()).map((row) => row.data).toList();
    final beforeAuditCount = (await fixture.database.customSelect(
      'SELECT COUNT(*) AS row_count FROM audit_logs',
    ).getSingle()).read<int>('row_count');
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_reject_technical_log_clear
      BEFORE DELETE ON app_logs
      WHEN OLD.id = 'm03-clear-atomicity-target'
      BEGIN SELECT RAISE(ABORT, 'M03 injected technical clear failure'); END;
    ''');

    await expectLater(
      AppLogger.deleteAll(includeImportant: true),
      throwsA(predicate<Object>(
        (error) => error.toString().contains('M03 injected technical clear failure'),
      )),
    );
    final afterLogs = (await fixture.database.customSelect(
      'SELECT id, created_at, level, area, action, message, is_important '
      'FROM app_logs ORDER BY id',
    ).get()).map((row) => row.data).toList();
    final afterAuditCount = (await fixture.database.customSelect(
      'SELECT COUNT(*) AS row_count FROM audit_logs',
    ).getSingle()).read<int>('row_count');

    expect(afterLogs, beforeLogs);
    expect(afterAuditCount, beforeAuditCount);
    await fixture.database.customStatement(
      'DROP TRIGGER m03_reject_technical_log_clear',
    );
  });
}
