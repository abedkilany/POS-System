import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-040 failed cleanup preserves the eligible log row', () async {
    final fixture = await M03Fixture.open();
    const logId = 'm03-aborted-log-cleanup';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[
        logId,
        DateTime.now().toUtc().subtract(const Duration(days: 20)).toIso8601String(),
        'warning',
        'maintenance',
        'm03_cleanup_failure',
        'Eligible non-important log',
      ],
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_old_log_cleanup
      BEFORE DELETE ON app_logs
      WHEN OLD.id = 'm03-aborted-log-cleanup'
      BEGIN
        SELECT RAISE(ABORT, 'injected log cleanup failure');
      END;
    ''');

    await expectLater(AppLogger.cleanup(), throwsA(anything));
    final remaining = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM app_logs WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(logId),
      ],
    ).getSingle();
    expect(remaining.read<int>('count'), 1);
  });
}
