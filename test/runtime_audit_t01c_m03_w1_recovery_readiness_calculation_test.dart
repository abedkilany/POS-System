import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/maintenance/phase10_health_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recovery readiness aggregates independently prepared checks', () async {
    final fixture = await M03Fixture.open();
    final now = DateTime.now().toUtc();
    await fixture.store.runtime.updateIdentity(
      fixture.store.runtime.identity.copyWith(
        recoveryKey: 'M03-VALID-RECOVERY-KEY',
      ),
    );
    await LocalAutoBackupService.saveSettings(
      const LocalAutoBackupSettings(
        enabled: true,
        locationPath: '/m03/recovery',
        dailyCount: 5,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );
    await LocalDatabaseService.setString(
      'local_auto_backup_last_success_v1',
      now.toIso8601String(),
    );
    await LocalDatabaseService.setString(
      'phase10_last_recovery_verification_v1',
      now.toIso8601String(),
    );

    final health = await Phase10HealthService(fixture.store).run(deep: false);
    final readiness =
        await DisasterRecoveryService(fixture.store).assessReadiness();
    final expectedReady = health.criticalCount == 0;

    expect(readiness.checks['hostDevice'], isTrue);
    expect(readiness.checks['recoveryKey'], isTrue);
    expect(readiness.checks['localBackupEnabled'], isTrue);
    expect(readiness.checks['recentBackup'], isTrue);
    expect(readiness.checks['recentRestoreDrill'], isTrue);
    expect(readiness.checks['healthGate'], expectedReady);
    expect(readiness.ready, expectedReady);
    expect(readiness.ready, readiness.checks.values.every((value) => value));
  });
}
