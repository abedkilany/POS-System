import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/core/services/startup_timing_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _writeTechnical(
  M03Fixture fixture, {
  required String id,
  required String message,
  required DateTime time,
  bool important = false,
}) =>
    fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [id, time.toIso8601String(), 'warning', 'maintenance', 'm03', message, important ? 1 : 0],
    );

Future<void> _writeAudit(String entity, String summary) => AuditLogger.record(
      entityType: 'product',
      entityId: entity,
      action: 'm03_change',
      summary: summary,
    );

Future<AppLocalizations> _openPage(WidgetTester tester, M03Fixture fixture) async {
  m03UseWideView(tester);
  await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
  await tester.pumpAndSettle();
  return AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
}

Future<void> _search(WidgetTester tester, String filter) async {
  await tester.enterText(find.byType(TextField), filter);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

Future<Object?> _download(
  WidgetTester tester,
  String tooltip,
  File output,
) async {
  final picker = M03SavePicker(output.path);
  m03UsePicker(picker);
  final contents = await tester.runAsync(() async {
    await tester.tap(find.byTooltip(tooltip));
    return m03ReadWrittenJson(output);
  });
  await tester.pumpAndSettle();
  expect(picker.requests.single, endsWith('.json'));
  return contents;
}

Completer<String> _captureClipboard() {
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final captured = Completer<String>();
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final args = call.arguments as Map<Object?, Object?>;
      captured.complete(args['text'] as String);
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  return captured;
}

void main() {
  testWidgets('M03 diagnostics search displays matching technical and audit rows', (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final now = DateTime.now().toUtc();
    await _writeTechnical(fixture, id: 'm03-search-1', message: 'garden technical needle', time: now);
    await _writeTechnical(fixture, id: 'm03-search-2', message: 'orchard technical control', time: now);
    await _writeAudit('m03-search-3', 'garden audit needle');
    await _writeAudit('m03-search-4', 'orchard audit control');
    final tr = await _openPage(tester, fixture);
    expect(find.text('orchard technical control'), findsOneWidget);
    await _search(tester, ' garden ');
    expect(find.text('garden technical needle'), findsOneWidget);
    expect(find.text('orchard technical control'), findsNothing);
    await tester.tap(find.text(tr.text('audit_logs')));
    await tester.pumpAndSettle();
    expect(find.text('garden audit needle'), findsOneWidget);
    expect(find.text('orchard audit control'), findsNothing);
    await _search(tester, 'm03-no-such-record');
    expect(find.text(tr.text('no_audit_logs_found')), findsOneWidget);
    await tester.tap(find.text(tr.text('technical_logs')));
    await tester.pumpAndSettle();
    expect(find.text(tr.text('no_technical_logs_found')), findsOneWidget);
  });

  testWidgets('M03 displayed and all diagnostics downloads preserve the scope of their own query',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = Directory.systemTemp.createTempSync('m03-diagnostics-');
    addTearDown(() => directory.deleteSync(recursive: true));
    await fixture.database.customStatement('''
      WITH RECURSIVE numbers(n) AS (
        VALUES (1) UNION ALL SELECT n + 1 FROM numbers WHERE n < 1001
      )
      INSERT INTO app_logs (id, created_at, level, area, action, message, is_important)
      SELECT printf('m03-batch-%04d', n), strftime('%Y-%m-%dT%H:%M:%fZ', 1700000000 + n, 'unixepoch'),
        'info', 'maintenance', 'm03', 'M03 match download', 0
      FROM numbers
    ''');
    await _writeTechnical(fixture, id: 'm03-export-unrelated', message: 'unrelated sample', time: DateTime.now().toUtc());
    await _writeAudit('m03-export-audit', 'M03 match download audit');
    await _writeAudit('m03-export-audit-control', 'unrelated audit sample');
    final tr = await _openPage(tester, fixture);
    await _search(tester, ' M03 match download ');

    final displayed = await _download(
      tester,
      tr.text('download_displayed_data'),
      File('${directory.path}/displayed.json'),
    ) as Map<String, dynamic>;
    final all = await _download(
      tester,
      tr.text('download_all_data'),
      File('${directory.path}/all.json'),
    ) as Map<String, dynamic>;
    final displayedIds = (displayed['technicalLogs'] as List<dynamic>)
        .map((row) => row['id']).toList();
    final allIds = (all['technicalLogs'] as List<dynamic>)
        .map((row) => row['id']).toList();
    final expectedIds = List<String>.generate(
      1001,
      (index) => 'm03-batch-${(1001 - index).toString().padLeft(4, '0')}',
    );
    expect(displayed['filters'], {
      'search': 'M03 match download', 'area': '', 'level': '', 'entityType': '',
    });
    expect(displayedIds, expectedIds.take(1000));
    expect(allIds, expectedIds);
    for (final report in [displayed, all]) {
      expect((report['auditLogs'] as List<dynamic>).map((row) => row['entityId']), [
        'm03-export-audit',
      ]);
    }
    expect(all['summary'], isA<Map<String, dynamic>>());
  });

  testWidgets('M03 diagnostics report sends filtered fixture records to the clipboard', (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final now = DateTime.now().toUtc();
    await _writeTechnical(fixture, id: 'm03-copy-target', message: 'clipboard matching log', time: now);
    await _writeTechnical(fixture, id: 'm03-copy-control', message: 'unrelated log', time: now);
    await _writeAudit('m03-copy-audit', 'clipboard matching audit');
    final clipboard = _captureClipboard();
    final tr = await _openPage(tester, fixture);
    await _search(tester, 'clipboard matching');
    final copied = await tester.runAsync(() async {
      await tester.tap(find.byTooltip(tr.text('copy_report')));
      return clipboard.future.timeout(const Duration(seconds: 5));
    });
    await tester.pumpAndSettle();
    final report = jsonDecode(copied!) as Map<String, dynamic>;
    expect(report['store']['storeId'], 'ST-M03AUDIT');
    final technical = (report['technicalLogs'] as List<dynamic>).single;
    final audit = (report['auditLogs'] as List<dynamic>).single;
    expect(technical['id'], 'm03-copy-target');
    expect(technical['message'], 'clipboard matching log');
    expect(audit['entityId'], 'm03-copy-audit');
    expect(audit['summary'], 'clipboard matching audit');
    expect(report['maintenance'], isA<Map<String, dynamic>>());
  });

  testWidgets('M03 concurrent technical-log clears preserve append-only audit rows',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final now = DateTime.now().toUtc();
    await _writeTechnical(
      fixture,
      id: 'm03-concurrent-clear-regular',
      message: 'regular diagnostic record',
      time: now,
    );
    await _writeTechnical(
      fixture,
      id: 'm03-concurrent-clear-important',
      message: 'important diagnostic record',
      time: now,
      important: true,
    );
    await _writeAudit('m03-concurrent-clear-audit', 'retained audit record');
    final before = await fixture.database.customSelect(
      "SELECT COUNT(*) AS row_count FROM app_logs "
      "WHERE id LIKE 'm03-concurrent-clear-%'",
    ).getSingle();
    expect(before.read<int>('row_count'), 2);

    final removed = await Future.wait<int>([
      AppLogger.deleteAll(includeImportant: true),
      AppLogger.deleteAll(includeImportant: true),
    ]);

    expect(removed.reduce((left, right) => left + right), 2);
    final remainingTechnical = await fixture.database.customSelect(
      "SELECT COUNT(*) AS row_count FROM app_logs "
      "WHERE id LIKE 'm03-concurrent-clear-%'",
    ).getSingle();
    final retainedAudit = await fixture.database.customSelect(
      "SELECT summary FROM audit_logs WHERE entity_id = 'm03-concurrent-clear-audit'",
    ).getSingle();
    expect(remainingTechnical.read<int>('row_count'), 0);
    expect(retainedAudit.read<String>('summary'), 'retained audit record');
  });

  testWidgets('M03 displayed diagnostics export remains after app fixture reopen',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('m03-diagnostics-restart-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/app.sqlite');
    final output = File('${directory.path}/displayed.json');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(() => fixture.close());
    await _writeTechnical(
      fixture,
      id: 'm03-restart-export-row',
      message: 'persisted export witness',
      time: DateTime.utc(2026, 8, 5, 12),
    );
    final tr = await _openPage(tester, fixture);
    final exported = await _download(
      tester,
      tr.text('download_displayed_data'),
      output,
    ) as Map<String, dynamic>;
    expect(
      (exported['technicalLogs'] as List<dynamic>)
          .map((row) => row['id']),
      contains('m03-restart-export-row'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await fixture.close();
    fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    await _openPage(tester, fixture);
    final reopenedExport =
        jsonDecode(output.readAsStringSync()) as Map<String, dynamic>;
    expect(reopenedExport, exported);
    expect(output.existsSync(), isTrue);
  });

  testWidgets('M03 all diagnostics export remains after app fixture reopen',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('m03-all-diagnostics-restart-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final databaseFile = File('${directory.path}/app.sqlite');
    final output = File('${directory.path}/all.json');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(() => fixture.close());
    await _writeTechnical(
      fixture,
      id: 'm03-all-restart-export-row',
      message: 'all diagnostics restart witness',
      time: DateTime.utc(2026, 8, 5, 12),
    );
    await _writeAudit('m03-all-restart-audit', 'all diagnostics audit witness');
    final tr = await _openPage(tester, fixture);
    final exported = await _download(
      tester,
      tr.text('download_all_data'),
      output,
    ) as Map<String, dynamic>;
    expect(
      (exported['technicalLogs'] as List<dynamic>)
          .map((row) => row['id']),
      contains('m03-all-restart-export-row'),
    );
    expect(
      (exported['auditLogs'] as List<dynamic>)
          .map((row) => row['entityId']),
      contains('m03-all-restart-audit'),
    );
    expect(exported['summary'], isA<Map<String, dynamic>>());

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await fixture.close();
    fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    await _openPage(tester, fixture);

    expect(jsonDecode(output.readAsStringSync()), exported);
    expect(output.existsSync(), isTrue);
  });

  testWidgets('M03 log cleanup and clear persist their technical scope and retain business audit rows',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final now = DateTime.now().toUtc();
    final old = now.subtract(const Duration(days: 30));
    await _writeTechnical(fixture, id: 'm03-retention-old', message: 'discard old', time: old);
    await _writeTechnical(fixture, id: 'm03-retention-recent', message: 'retain new', time: now);
    await _writeTechnical(fixture, id: 'm03-retention-valuable', message: 'retain important', time: old, important: true);
    await _writeAudit('m03-retention-audit', 'retained business audit');
    Future<List<String>> technicalIds() async => (await fixture.database.customSelect(
      "SELECT id FROM app_logs WHERE id LIKE 'm03-retention-%' ORDER BY id",
    ).get()).map((row) => row.read<String>('id')).toList();
    Future<String> auditSummary() async => (await fixture.database.customSelect(
      "SELECT summary FROM audit_logs WHERE entity_id = 'm03-retention-audit'",
    ).getSingle()).read<String>('summary');

    final tr = await _openPage(tester, fixture);
    final cleanup = find.widgetWithText(OutlinedButton, tr.text('delete_old_non_important_logs'));
    final clear = find.widgetWithText(OutlinedButton, tr.text('clear_all_technical_logs'));
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(cleanup);
      await tester.pumpAndSettle();
      expect(await technicalIds(), ['m03-retention-recent', 'm03-retention-valuable']);
      expect(await auditSummary(), 'retained business audit');
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(await technicalIds(), isEmpty);
      expect(await auditSummary(), 'retained business audit');
    }
  });

  testWidgets('M03 startup timing action copies the recorded milestone and its status', (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final clipboard = _captureClipboard();
    StartupTimingService.event('M03 validation complete', category: 'm03_audit', details: 'isolated fixture');
    final tr = await _openPage(tester, fixture);
    await tester.tap(find.widgetWithText(TextButton, tr.text('copy')));
    await tester.pumpAndSettle();
    final report = await clipboard.future;
    expect(report, contains('m03_audit :: M03 validation complete'));
    expect(report, contains('status=ok | isolated fixture'));
    expect(report, contains('recordCount:'));
  });

  test('M03 rejected technical-log delete preserves all durable log rows', () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final now = DateTime.now().toUtc();
    await _writeTechnical(
      fixture,
      id: 'm03-delete-failure-regular',
      message: 'regular row survives rejected clear',
      time: now,
    );
    await _writeTechnical(
      fixture,
      id: 'm03-delete-failure-important',
      message: 'important row survives rejected clear',
      time: now,
      important: true,
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_reject_technical_log_delete
      BEFORE DELETE ON app_logs
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected technical-log delete failure');
      END;
    ''');

    await expectLater(
      AppLogger.deleteAll(includeImportant: true),
      throwsA(predicate<Object>((error) => error
          .toString()
          .contains('M03 injected technical-log delete failure'))),
    );

    final rows = await fixture.database.customSelect(
      "SELECT id FROM app_logs WHERE id LIKE 'm03-delete-failure-%' ORDER BY id",
    ).get();
    expect(
      rows.map((row) => row.read<String>('id')).toList(),
      <String>[
        'm03-delete-failure-important',
        'm03-delete-failure-regular',
      ],
    );
  });
}
