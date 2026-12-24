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
    'M03 session without maintenance permission cannot reach technical log clear',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-denied-clear-technical',
          '2026-02-01T00:00:00.000Z',
          'warning',
          'maintenance',
          'fixture',
          'Must remain while clear action is unavailable',
          0,
        ],
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-no-maintenance-manage',
          fullName: 'M03 restricted session',
          username: 'm03-no-maintenance-manage',
          passwordHash: '',
          roleId: 'm03-no-maintenance-manage',
        ),
        currentRole: 'm03-no-maintenance-manage',
        permissions: const <String>{},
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
      final retainedLog = await fixture.database.customSelect(
        "SELECT id FROM app_logs WHERE id = 'm03-denied-clear-technical'",
      ).getSingle();
      expect(retainedLog.read<String>('id'), 'm03-denied-clear-technical');
    },
  );
}
