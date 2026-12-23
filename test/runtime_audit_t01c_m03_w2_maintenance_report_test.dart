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
