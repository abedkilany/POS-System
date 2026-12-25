import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-040 view-only maintenance session can trigger log cleanup',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const logId = 'm03-view-only-cleanup-permission';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[
        logId,
        DateTime.now().subtract(const Duration(days: 20)).toIso8601String(),
        'warning',
        'maintenance',
        'm03_permission_probe',
        'Old non-important log',
      ],
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-view-only-maintenance',
        fullName: 'M03 view-only maintenance',
        username: 'm03-view-only-maintenance',
        passwordHash: '',
        roleId: 'm03-view-only-maintenance',
      ),
      currentRole: 'm03-view-only-maintenance',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );

    await tester.pumpWidget(
      m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    expect(fixture.store.security.hasPermission(AppPermission.maintenanceManage),
        isFalse);
    await tester.tap(find.text(tr.text('delete_old_non_important_logs')));
    await tester.pumpAndSettle();

    final remaining = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM app_logs WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(logId),
      ],
    ).getSingle();
    expect(remaining.read<int>('count'), 0);
  });
}
