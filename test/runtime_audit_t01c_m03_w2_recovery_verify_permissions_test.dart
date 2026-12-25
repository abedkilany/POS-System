import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
      'M03 maintenance view-only actor cannot verify the latest backup',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const lastVerificationKey = 'phase10_last_recovery_verification_v1';
    const verifiedPathKey = 'phase10_last_recovery_verified_path_v1';
    const previousTime = '2026-01-01T00:00:00.000Z';
    const previousPath = '/m03/previously-verified.vtb';
    await LocalDatabaseService.setString(lastVerificationKey, previousTime);
    await LocalDatabaseService.setString(verifiedPathKey, previousPath);

    const viewerPermissions = <String>{AppPermission.maintenanceView};
    await tester.runAsync(() => fixture.store.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm03-w2-recovery-viewer',
            fullName: 'M03 Recovery Viewer',
            username: 'm03-w2-recovery-viewer',
            passwordHash: '',
            roleId: 'm03-w2-recovery-viewer',
            extraPermissions: viewerPermissions,
          ),
          currentRole: 'M03 Recovery Viewer',
          permissions: viewerPermissions,
          rememberLogin: false,
        ));
    expect(fixture.store.security.canViewMaintenance, isTrue);
    expect(fixture.store.security.canManageMaintenance, isFalse);
    expect(fixture.store.security.hasPermission(AppPermission.backupExport),
        isFalse);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(MaintenancePage)));
    final verifyButton = find.ancestor(
      of: find.text(tr.text('verify_latest_backup')),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(verifyButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(verifyButton).onPressed, isNull);
    await tester.tap(verifyButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    final persisted = await fixture.database.customSelect(
      'SELECT key, value FROM settings WHERE key IN (?, ?)',
      variables: const <Variable<Object>>[
        Variable.withString(lastVerificationKey),
        Variable.withString(verifiedPathKey),
      ],
    ).get();
    expect(
      {
        for (final row in persisted)
          row.read<String>('key'): row.read<String>('value'),
      },
      {
        lastVerificationKey: previousTime,
        verifiedPathKey: previousPath,
      },
    );
    final verificationAudits = await fixture.database.customSelect(
      "SELECT action FROM audit_logs WHERE entity_type = 'disaster_recovery' "
      "AND action IN ('recovery_backup_verified', "
      "'recovery_backup_verification_failed') AND store_id = ?",
      variables: <Variable<Object>>[
        Variable.withString(fixture.store.runtime.identity.storeId),
      ],
    ).get();
    expect(verificationAudits, isEmpty);
  });
}
