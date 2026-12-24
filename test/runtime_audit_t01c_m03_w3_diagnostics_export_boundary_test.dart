import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _writeTechnical(M03Fixture fixture) =>
    fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        'm03-empty-export-technical',
        '2026-02-01T00:00:00.000Z',
        'warning',
        'maintenance',
        'fixture',
        'known technical export row',
        1,
      ],
    );

Future<void> _writeAudit() => AuditLogger.record(
      entityType: 'm03_fixture',
      entityId: 'm03-empty-export-audit',
      action: 'fixture',
      summary: 'known audit export row',
    );

void main() {
  testWidgets(
    'M03 all diagnostics export remains valid when the search has no matches',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await _writeTechnical(fixture);
      await _writeAudit();
      await AuditLogger.flushPending();
      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final page = find.byType(DiagnosticsPage);
      final tr = AppLocalizations.of(tester.element(page));
      await tester.enterText(find.byType(TextField), 'm03-no-matching-log');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('no_technical_logs_found')), findsOneWidget);

      final directory = Directory.systemTemp.createTempSync('m03-empty-export-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final output = File('${directory.path}/all.json');
      final picker = M03SavePicker(output.path);
      m03UsePicker(picker);
      final contents = await tester.runAsync(() async {
        await tester.tap(find.byTooltip(tr.text('download_all_data')));
        return m03ReadWrittenJson(output);
      });
      await tester.pumpAndSettle();

      expect(picker.requests, hasLength(1));
      final report = jsonDecode(jsonEncode(contents)) as Map<String, dynamic>;
      expect(report['technicalLogs'], isEmpty);
      expect(report['auditLogs'], isEmpty);
      expect(report['summary'], isA<Map<String, dynamic>>());
    },
  );
}
