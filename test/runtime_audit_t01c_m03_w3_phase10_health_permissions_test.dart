import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/phase10_health_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 maintenance-view actor can run the read-only Phase 10 health check',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-health-view-only',
          fullName: 'M03 health viewer',
          username: 'm03-health-view-only',
          passwordHash: '',
          roleId: 'm03-health-view-only',
        ),
        currentRole: 'm03-health-view-only',
        permissions: const <String>{AppPermission.maintenanceView},
        rememberLogin: false,
      );

      expect(
        fixture.store.security.hasPermission(AppPermission.maintenanceView),
        isTrue,
      );
      expect(
        fixture.store.security.hasPermission(AppPermission.maintenanceManage),
        isFalse,
      );
      final report = await Phase10HealthService(fixture.store).run(deep: false);
      final ids = report.checks.map((check) => check.id).toSet();

      expect(report.generatedAt.isUtc, isTrue);
      expect(ids, containsAll(<String>{
        'phase10_sqlite_integrity',
        'phase10_foreign_keys',
        'phase10_audit_chain',
        'phase10_business_data',
        'phase10_inventory_traceability',
        'phase10_accounting_integrity',
      }));
      expect(ids, isNot(contains('phase10_sqlite_unavailable')));
    },
  );
}
