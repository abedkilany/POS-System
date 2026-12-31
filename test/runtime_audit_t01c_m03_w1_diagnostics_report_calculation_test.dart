import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('diagnostics report combines independently counted log rows',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final baseline = await fixture.database.customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM app_logs) AS app_count, '
      '(SELECT COUNT(*) FROM audit_logs) AS audit_count',
    ).getSingle();
    final now = DateTime.now().toUtc().toIso8601String();
    await fixture.database.customStatement(
      'INSERT INTO app_logs '
      '(id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        'm03-w1-report-calculation',
        now,
        'warning',
        'maintenance',
        'report_calculation',
        'fixture log count input',
        0,
      ],
    );
    await AuditLogger.record(
      entityType: 'settings',
      entityId: 'm03-w1-report-calculation',
      action: 'report_calculation',
      summary: 'fixture audit count input',
    );

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final copied = Completer<String>();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<Object?, Object?>;
        copied.complete(args['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    final copiedText = await tester.runAsync(() async {
      await tester.tap(find.byTooltip(tr.text('copy_report')));
      return copied.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();

    final rows = await fixture.database.customSelect(
      'SELECT '
      '(SELECT COUNT(*) FROM app_logs) AS app_count, '
      '(SELECT COUNT(*) FROM audit_logs) AS audit_count',
    ).getSingle();
    final report = jsonDecode(copiedText!) as Map<String, dynamic>;
    expect(rows.read<int>('app_count'), baseline.read<int>('app_count') + 1);
    expect(rows.read<int>('audit_count'), baseline.read<int>('audit_count') + 1);
    expect(report['logCounts'], <String, int>{
      'appLogs': rows.read<int>('app_count'),
      'auditLogs': rows.read<int>('audit_count'),
    });
  });

  testWidgets('copy diagnostics report handles a no-match filter',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final now = DateTime.now().toUtc().toIso8601String();
    await fixture.database.customStatement(
      'INSERT INTO app_logs '
      '(id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        'm03-w1-no-match-report',
        now,
        'warning',
        'maintenance',
        'boundary',
        'visible before filter',
        0,
      ],
    );
    await AuditLogger.record(
      entityType: 'settings',
      entityId: 'm03-w1-no-match-report',
      action: 'boundary',
      summary: 'visible before filter',
    );

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final copied = Completer<String>();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<Object?, Object?>;
        copied.complete(args['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    await tester.enterText(find.byType(TextField), 'no matching fixture row');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    final copiedText = await tester.runAsync(() async {
      await tester.tap(find.byTooltip(tr.text('copy_report')));
      return copied.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    final report = jsonDecode(copiedText!) as Map<String, dynamic>;
    expect(report['technicalLogs'], isEmpty);
    expect(report['auditLogs'], isEmpty);
  });
}
