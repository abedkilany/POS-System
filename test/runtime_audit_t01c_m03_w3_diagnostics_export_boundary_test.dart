import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _writeTechnical(
  M03Fixture fixture, {
  required String id,
  required String message,
  required DateTime time,
}) =>
    fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, 0)',
      [id, time.toIso8601String(), 'warning', 'maintenance', 'm03', message],
    );

Future<void> _search(WidgetTester tester, String filter) async {
  await tester.enterText(find.byType(TextField), filter);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<Map<String, dynamic>> _downloadAll(
  WidgetTester tester,
  M03SavePicker picker,
  File output,
  String tooltip,
) async {
  m03UsePicker(picker);
  final contents = await tester.runAsync(() async {
    await tester.tap(find.byTooltip(tooltip));
    return m03ReadWrittenJson(output);
  });
  await tester.pumpAndSettle();
  expect(picker.requests.single, endsWith('.json'));
  return contents as Map<String, dynamic>;
}

void main() {
  testWidgets('M03 all diagnostics export remains valid when search has no matches',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = Directory.systemTemp.createTempSync('m03-empty-export-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final output = File('${directory.path}/all.json');
    final picker = M03SavePicker(output.path);
    final timestamp = DateTime.utc(2026, 6, 15, 12);

    await _writeTechnical(
      fixture,
      id: 'm03-empty-export-tech-a',
      message: 'seed technical record alpha',
      time: timestamp,
    );
    await _writeTechnical(
      fixture,
      id: 'm03-empty-export-tech-b',
      message: 'seed technical record beta',
      time: timestamp.add(const Duration(seconds: 1)),
    );
    await AuditLogger.record(
      entityType: 'product',
      entityId: 'm03-empty-export-audit-a',
      action: 'm03_test',
      summary: 'seed audit record alpha',
    );
    await AuditLogger.record(
      entityType: 'product',
      entityId: 'm03-empty-export-audit-b',
      action: 'm03_test',
      summary: 'seed audit record beta',
    );
    final technicalSeedCount = await fixture.database.customSelect(
      "SELECT COUNT(*) AS count FROM app_logs WHERE id LIKE 'm03-empty-export-tech-%'",
    ).getSingle();
    final auditSeedCount = await fixture.database.customSelect(
      "SELECT COUNT(*) AS count FROM audit_logs WHERE entity_id LIKE 'm03-empty-export-audit-%'",
    ).getSingle();
    expect(technicalSeedCount.read<int>('count'), 2);
    expect(auditSeedCount.read<int>('count'), 2);

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
    await _search(tester, 'm03-no-record-matches-this-filter');

    expect(find.text(tr.text('no_technical_logs_found')), findsOneWidget);
    final report = await _downloadAll(
      tester,
      picker,
      output,
      tr.text('download_all_data'),
    );

    expect(report['technicalLogs'], isEmpty);
    expect(report['auditLogs'], isEmpty);
    expect(report['summary'], isA<Map<String, dynamic>>());
    expect(report['localDatabaseKeys'], isA<List<dynamic>>());
    expect(output.existsSync(), isTrue);
    expect(jsonDecode(output.readAsStringSync()), report);
  });
}
