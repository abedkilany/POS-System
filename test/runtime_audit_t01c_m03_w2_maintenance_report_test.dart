import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 maintenance exports the diagnostic report to the selected file',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = await Directory.systemTemp.createTemp('m03-report-');
    addTearDown(() => directory.delete(recursive: true));
    final output = File('${directory.path}/selected-technical-report.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
    await tester.pumpAndSettle();
    final exportButton = find.widgetWithText(
      OutlinedButton,
      'Export technical report',
    );
    expect(exportButton, findsOneWidget);
    expect(tester.widget<OutlinedButton>(exportButton).onPressed, isNotNull);

    await tester.tap(exportButton);
    await tester.pumpAndSettle();
    final report = await m03ReadWrittenJson(output);

    expect(picker.requests, hasLength(1));
    expect(picker.requests.single, startsWith('ventio_technical_report_'));
    expect(picker.requests.single, endsWith('.json'));
    expect(report, isA<Map<String, dynamic>>());
    expect((report as Map<String, dynamic>).keys,
        containsAll(['maintenance', 'startupTimingSummary', 'startupTiming']));
    expect(jsonDecode(output.readAsStringSync()), report);
  });
}
