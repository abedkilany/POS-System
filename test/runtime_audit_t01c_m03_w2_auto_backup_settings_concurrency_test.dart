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
  });
}
