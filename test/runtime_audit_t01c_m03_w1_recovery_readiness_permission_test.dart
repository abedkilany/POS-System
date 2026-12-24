import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('maintenance viewer cannot run recovery readiness',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-recovery-viewer',
        fullName: 'M03 recovery viewer',
        username: 'm03-recovery-viewer',
        passwordHash: '',
        roleId: 'm03-recovery-viewer',
      ),
      currentRole: 'm03-recovery-viewer',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );

    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();

    final tr = AppLocalizations.of(
      tester.element(find.byType(MaintenancePage)),
    );
    final action = tester.widget<OutlinedButton>(
      find.widgetWithText(
        OutlinedButton,
        tr.text('disaster_recovery_readiness'),
      ),
    );
    expect(fixture.store.security.canManageMaintenance, isFalse);
    expect(action.onPressed, isNull);
    expect(find.text(tr.text('disaster_recovery_not_ready')), findsNothing);
  });

  testWidgets('maintenance viewer cannot open technical diagnostics',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-diagnostics-viewer',
        fullName: 'M03 diagnostics viewer',
        username: 'm03-diagnostics-viewer',
        passwordHash: '',
        roleId: 'm03-diagnostics-viewer',
      ),
      currentRole: 'm03-diagnostics-viewer',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );

    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();

    final tr = AppLocalizations.of(
      tester.element(find.byType(MaintenancePage)),
    );
    final diagnostics = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, tr.text('diagnostics')),
    );
    expect(fixture.store.security.canManageMaintenance, isFalse);
    expect(diagnostics.onPressed, isNull);
  });
}
