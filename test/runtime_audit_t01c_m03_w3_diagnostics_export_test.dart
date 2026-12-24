import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 all diagnostics export writes known technical and audit rows',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.database.customStatement(
        'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          'm03-normal-export-technical',
          '2026-02-01T00:00:00.000Z',
          'warning',
          'maintenance',
          'fixture',
          'known technical export row',
          1,
        ],
      );
      await AuditLogger.record(
        entityType: 'm03_fixture',
        entityId: 'm03-normal-export-audit',
        action: 'fixture',
        summary: 'known audit export row',
      );
      await AuditLogger.flushPending();
      await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(DiagnosticsPage)),
      );

      final directory = Directory.systemTemp.createTempSync('m03-normal-export-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final output = File('${directory.path}/all.json');
      final picker = M03SavePicker(output.path);
      m03UsePicker(picker);
      final contents = await tester.runAsync(() async {
        await tester.tap(find.byTooltip(tr.text('download_all_data')));
        return m03ReadWrittenJson(output);
      });
      await tester.pumpAndSettle();

      final report = jsonDecode(jsonEncode(contents)) as Map<String, dynamic>;
      expect(picker.requests, hasLength(1));
      expect(
        (report['technicalLogs'] as List<dynamic>)
            .map((row) => (row as Map<String, dynamic>)['id']),
        contains('m03-normal-export-technical'),
      );
      expect(
        (report['auditLogs'] as List<dynamic>)
            .map((row) => (row as Map<String, dynamic>)['entityId']),
        contains('m03-normal-export-audit'),
      );
      expect(report['summary'], isA<Map<String, dynamic>>());
    },
  );
}
