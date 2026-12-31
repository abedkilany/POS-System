import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-040 overlapping cleanup calls delete an eligible log once',
      () async {
    final fixture = await M03Fixture.open();
    const logId = 'm03-overlapping-log-cleanup';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[
        logId,
        DateTime.now().toUtc().subtract(const Duration(days: 20)).toIso8601String(),
        'warning',
        'maintenance',
        'm03_cleanup_concurrency',
        'Eligible non-important log',
      ],
    );

    final results = await Future.wait<int>(<Future<int>>[
      AppLogger.cleanup(),
      AppLogger.cleanup(),
    ]);
    expect(results.reduce((total, removed) => total + removed), 1);
    final remaining = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM app_logs WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(logId),
      ],
    ).getSingle();
    expect(remaining.read<int>('count'), 0);
  });
}
