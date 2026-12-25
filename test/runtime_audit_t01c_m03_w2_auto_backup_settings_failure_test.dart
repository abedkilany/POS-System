import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-027 settings save exposes a partial preference write on failure',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await LocalAutoBackupService.saveSettings(
      const LocalAutoBackupSettings(
        enabled: false,
        locationPath: '/m03/backup-before',
        dailyCount: 5,
        weeklyCount: 3,
        monthlyCount: 2,
      ),
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_abort_auto_backup_monthly_update
      BEFORE INSERT ON settings
      WHEN NEW.key = 'local_auto_backup_monthly_count_v1'
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected monthly preference failure');
      END;
    ''');

    await expectLater(
      LocalAutoBackupService.saveSettings(
        const LocalAutoBackupSettings(
          enabled: true,
          locationPath: '/m03/backup-after',
          dailyCount: 9,
          weeklyCount: 6,
          monthlyCount: 8,
        ),
      ),
      throwsA(predicate<Object>(
        (error) => error.toString().contains('M03 injected monthly preference failure'),
      )),
    );

    final afterFailure = await LocalAutoBackupService.loadSettings();
    expect(afterFailure.enabled, isTrue);
    expect(afterFailure.locationPath, '/m03/backup-after');
    expect(afterFailure.dailyCount, 9);
    expect(afterFailure.weeklyCount, 6);
    expect(afterFailure.monthlyCount, 2);
  });
}
