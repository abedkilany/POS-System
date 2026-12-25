import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 maintenance exports the diagnostic report to the selected file',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = Directory.systemTemp.createTempSync('m03-report-');
    addTearDown(() => directory.delete(recursive: true));
    final output = File('${directory.path}/selected-technical-report.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final exportButton = find.ancestor(
      of: find.text('Export technical report'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(exportButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(exportButton).onPressed, isNotNull);

    await tester.ensureVisible(exportButton);
    final report = await tester.runAsync(() async {
      await tester.tap(exportButton);
      return m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();

    expect(picker.requests, hasLength(1));
    expect(picker.requests.single, startsWith('ventio_technical_report_'));
    expect(picker.requests.single, endsWith('.json'));
    expect(report, isA<Map<String, dynamic>>());
    expect((report as Map<String, dynamic>).keys,
        containsAll(['maintenance', 'startupTimingSummary', 'startupTiming']));
    expect(jsonDecode(output.readAsStringSync()), report);
    expect(fixture.store.security.canManageMaintenance, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final reopenedReport = await tester.runAsync(
      () => File(output.path).readAsString(),
    );
    expect(jsonDecode(reopenedReport!), report);

    const viewerGrants = {AppPermission.maintenanceView};
    await tester.runAsync(() => fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-maintenance-viewer',
        fullName: 'Maintenance viewer',
        username: 'm03-maintenance-viewer',
        passwordHash: '',
        roleId: 'm03-maintenance-viewer',
        extraPermissions: viewerGrants,
      ),
      currentRole: 'Maintenance viewer',
      permissions: viewerGrants,
      rememberLogin: false,
    ));
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    expect(fixture.store.security.canViewMaintenance, isTrue);
    expect(fixture.store.security.canManageMaintenance, isFalse);
    expect(exportButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(exportButton).onPressed, isNull);
    await tester.tap(exportButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(picker.requests, hasLength(1));
    expect(jsonDecode(output.readAsStringSync()), report);
  });

  testWidgets('M03 exported report remains available after a fresh app instance',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('m03-report-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/app.sqlite');
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    final output = File('${directory.path}/restart-technical-report.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final exportButton = find.ancestor(
      of: find.text('Export technical report'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(exportButton, findsOneWidget);
    await tester.ensureVisible(exportButton);
    await tester.tap(exportButton);
    await tester.pumpAndSettle();
    final firstReport = jsonDecode(output.readAsStringSync());
    expect(firstReport, isA<Map<String, dynamic>>());

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await fixture.close();
    final reopened = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    expect(reopened.store.runtime.identity.storeId, 'ST-M03AUDIT');
    await tester.pumpWidget(m03App(MaintenancePage(store: reopened.store)));
    await tester.pumpAndSettle();
    final reportAfterRestart = jsonDecode(output.readAsStringSync());

    expect(reportAfterRestart, firstReport);
    expect(picker.requests, hasLength(1));
    expect(output.existsSync(), isTrue);
  });

  testWidgets('M03 cancelled technical report save reports cancellation and writes no file',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = Directory.systemTemp.createTempSync('m03-report-cancel-');
    addTearDown(() => directory.delete(recursive: true));
    final expectedOutput = File('${directory.path}/cancelled-report.json');
    final picker = M03SavePicker(null);
    m03UsePicker(picker);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final exportButton = find.ancestor(
      of: find.text('Export technical report'),
      matching: find.byWidgetPredicate((widget) => widget is OutlinedButton),
    );
    expect(exportButton, findsOneWidget);
    await tester.ensureVisible(exportButton);
    await tester.tap(exportButton);
    await tester.pumpAndSettle();

    expect(picker.requests, hasLength(1));
    expect(picker.requests.single, startsWith('ventio_technical_report_'));
    expect(find.text('File save was cancelled.'), findsOneWidget);
    expect(expectedOutput.existsSync(), isFalse);
    expect(directory.listSync(), isEmpty);
  });
}
