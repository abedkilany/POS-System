import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 viewer without maintenance management cannot open diagnostics export',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final picker = M03SavePicker(null);
      m03UsePicker(picker);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-maintenance-view-only',
          fullName: 'M03 maintenance viewer',
          username: 'm03-maintenance-view-only',
          passwordHash: '',
          roleId: 'm03-maintenance-view-only',
        ),
        currentRole: 'm03-maintenance-view-only',
        permissions: const <String>{AppPermission.maintenanceView},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final diagnosticsButton = find.widgetWithText(
        OutlinedButton,
        tr.text('diagnostics'),
      );
      expect(diagnosticsButton, findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(diagnosticsButton).onPressed,
        isNull,
      );

      await tester.tap(diagnosticsButton);
      await tester.pumpAndSettle();

      expect(find.byType(DiagnosticsPage), findsNothing);
      expect(
        find.text(tr.text('verify_audit_integrity')),
        findsNothing,
      );
      expect(picker.requests, isEmpty);
    },
  );
}
