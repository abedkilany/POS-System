import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 checkpoint creation rejects a recovery key below the minimum length',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(recoveryKey: 'short'),
      );
      final before = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM audit_logs',
      ).getSingle()).read<int>('row_count');

      expect(
        fixture.store.security.hasPermission(AppPermission.maintenanceManage),
        isTrue,
      );
      expect(
        fixture.store.security.hasPermission(AppPermission.backupExport),
        isTrue,
      );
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
