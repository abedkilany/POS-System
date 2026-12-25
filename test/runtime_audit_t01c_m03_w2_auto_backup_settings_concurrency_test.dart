import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

bool _sameSettings(
  LocalAutoBackupSettings left,
  LocalAutoBackupSettings right,
) =>
    left.enabled == right.enabled &&
    left.locationPath == right.locationPath &&
    left.dailyCount == right.dailyCount &&
    left.weeklyCount == right.weeklyCount &&
    left.monthlyCount == right.monthlyCount;

void main() {
  test('SYS-027 overlapping settings saves leave one complete configuration',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const first = LocalAutoBackupSettings(
      enabled: true,
      locationPath: '/m03/backup-config-one',
      dailyCount: 3,
      weeklyCount: 2,
      monthlyCount: 1,
    );
    const second = LocalAutoBackupSettings(
      enabled: false,
      locationPath: '/m03/backup-config-two',
      dailyCount: 11,
      weeklyCount: 8,
      monthlyCount: 5,
    );

    await Future.wait(<Future<void>>[
      LocalAutoBackupService.saveSettings(first),
      LocalAutoBackupService.saveSettings(second),
    ]);

    final stored = await LocalAutoBackupService.loadSettings();
    expect(
      _sameSettings(stored, first) || _sameSettings(stored, second),
      isTrue,
      reason: 'Concurrent saves must not combine fields from separate intents.',
    );
    final rows = await fixture.database.customSelect(
      'SELECT key, value FROM settings WHERE key IN (?, ?, ?, ?, ?)',
      variables: const <Variable<Object>>[
        Variable.withString('local_auto_backup_enabled_v1'),
        Variable.withString('local_auto_backup_location_v1'),
        Variable.withString('local_auto_backup_daily_count_v1'),
        Variable.withString('local_auto_backup_weekly_count_v1'),
        Variable.withString('local_auto_backup_monthly_count_v1'),
      ],
    ).get();
    final durable = <String, String>{
      for (final row in rows)
        row.read<String>('key'): row.read<String>('value'),
    };
    final durableSettings = LocalAutoBackupSettings(
      enabled: durable['local_auto_backup_enabled_v1'] == 'true',
      locationPath: durable['local_auto_backup_location_v1'] ?? '',
      dailyCount: int.parse(durable['local_auto_backup_daily_count_v1']!),
      weeklyCount: int.parse(durable['local_auto_backup_weekly_count_v1']!),
      monthlyCount: int.parse(durable['local_auto_backup_monthly_count_v1']!),
    );
    expect(rows, hasLength(5));
    expect(
      _sameSettings(durableSettings, first) ||
          _sameSettings(durableSettings, second),
      isTrue,
      reason: 'Durable SQLite rows must form one complete save intent.',
    );
    expect(_sameSettings(stored, durableSettings), isTrue);
  });
}
