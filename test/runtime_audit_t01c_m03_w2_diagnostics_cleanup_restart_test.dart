import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-040 cleaned technical log remains absent after file reopen',
      () async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-log-cleanup-restart-',
    );
    final databaseFile = File('${directory.path}/logs.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    const logId = 'm03-cleaned-log-after-reopen';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[
        logId,
        DateTime.now().toUtc().subtract(const Duration(days: 20)).toIso8601String(),
        'warning',
        'maintenance',
        'm03_cleanup_restart',
        'Eligible non-important log',
      ],
    );

    expect(await AppLogger.cleanup(), 1);
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    final remaining = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM app_logs WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(logId),
      ],
    ).getSingle();
    expect(remaining.read<int>('count'), 0);
  });
}
