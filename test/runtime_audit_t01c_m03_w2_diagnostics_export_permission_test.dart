import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-038 maintenance-view actor can export displayed diagnostics',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const logId = 'm03-view-only-diagnostics-export';
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      <Object?>[
        logId,
        DateTime.now().toUtc().toIso8601String(),
        'warning',
        'maintenance',
        'm03_export_permission_probe',
        'View-only export row',
      ],
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-view-only-diagnostics',
        fullName: 'M03 view-only diagnostics',
        username: 'm03-view-only-diagnostics',
        passwordHash: '',
        roleId: 'm03-view-only-diagnostics',
      ),
      currentRole: 'm03-view-only-diagnostics',
      permissions: const <String>{AppPermission.maintenanceView},
      rememberLogin: false,
    );

    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-diagnostics-permission-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.pumpWidget(
      m03App(Scaffold(body: DiagnosticsPage(store: fixture.store))),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    expect(fixture.store.security.hasPermission(AppPermission.maintenanceManage),
        isFalse);

    final output = File('${directory.path}/displayed.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip(tr.text('download_displayed_data')));
      await m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();
    expect(picker.requests, hasLength(1));
    final report = jsonDecode(output.readAsStringSync()) as Map<String, dynamic>;
    expect(
      (report['technicalLogs'] as List<dynamic>)
          .any((row) => (row as Map<String, dynamic>)['id'] == logId),
      isTrue,
    );
  });
}
