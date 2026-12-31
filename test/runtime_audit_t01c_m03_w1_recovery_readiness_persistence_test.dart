import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:ventio/core/services/local_auto_backup_service.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recovery readiness reads the persisted backup and drill markers',
      () async {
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
        locationPath: '/m03/persisted-recovery',
        dailyCount: 5,
        weeklyCount: 2,
        monthlyCount: 1,
      ),
    );
    final backupAt = now.toIso8601String();
    final verifiedAt = now.toIso8601String();
    const backupKey = 'local_auto_backup_last_success_v1';
    const verifiedKey = 'phase10_last_recovery_verification_v1';
    await fixture.database.customStatement(
      'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
      variables: <Variable<Object>>[
        Variable<String>(backupKey),
        Variable<String>(backupAt),
        Variable<String>(backupAt),
      ],
    );
    await fixture.database.customStatement(
      'INSERT OR REPLACE INTO settings (key, value, updated_at) VALUES (?, ?, ?)',
      variables: <Variable<Object>>[
        Variable<String>(verifiedKey),
        Variable<String>(verifiedAt),
        Variable<String>(verifiedAt),
      ],
    );

    final readiness =
        await DisasterRecoveryService(fixture.store).assessReadiness();
    final rows = await fixture.database.customSelect(
      "SELECT key, value FROM settings WHERE key IN ('$backupKey', '$verifiedKey') ORDER BY key",
    ).get();

    expect(rows, hasLength(2));
    expect(
      rows.map((row) => row.read<String>('key')).toList(),
      <String>[backupKey, verifiedKey]..sort(),
    );
    final persisted = <String, String>{
      for (final row in rows)
        row.read<String>('key'): row.read<String>('value'),
    };
    expect(persisted[backupKey], backupAt);
    expect(persisted[verifiedKey], verifiedAt);
    expect(readiness.checks['recentBackup'], isTrue);
    expect(readiness.checks['recentRestoreDrill'], isTrue);
  });
}
