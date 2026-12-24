import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 checkpoint creation denies a session without maintenance or export grants',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-checkpoint-unprivileged',
          fullName: 'M03 unprivileged session',
          username: 'm03-checkpoint-unprivileged',
          passwordHash: '',
          roleId: 'm03-checkpoint-unprivileged',
        ),
        currentRole: 'm03-checkpoint-unprivileged',
        permissions: const <String>{},
        rememberLogin: false,
      );
      final before = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM audit_logs',
      ).getSingle()).read<int>('row_count');

      expect(fixture.store.security.hasPermission(AppPermission.maintenanceManage), isFalse);
      expect(fixture.store.security.hasPermission(AppPermission.backupExport), isFalse);
      await expectLater(
        DisasterRecoveryService(fixture.store).createVerifiedCheckpoint(),
        throwsA(isA<StateError>()),
      );

      final after = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM audit_logs',
      ).getSingle()).read<int>('row_count');
      expect(after, before);
    },
  );
}
