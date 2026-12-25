import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_logging_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Copy report places current technical and audit logs on clipboard',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    final now = DateTime.now().toUtc();
    await fixture.database.customStatement(
      'INSERT INTO app_logs (id, created_at, level, area, action, message, is_important) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        'm03-w1-copy-technical',
        now.toIso8601String(),
        'warning',
        'maintenance',
        'copy-report',
        'copied technical marker',
        0,
      ],
    );
    await AuditLogger.record(
      entityType: 'product',
      entityId: 'm03-w1-copy-audit',
      action: 'copy_report',
      summary: 'copied audit marker',
    );
    final clipboard = Completer<String>();
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<Object?, Object?>;
        clipboard.complete(args['text'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DiagnosticsPage)));
    await tester.tap(find.byTooltip(tr.text('copy_report')));
    await tester.pumpAndSettle();
    final report = jsonDecode(await clipboard.future) as Map<String, dynamic>;

    expect((report['technicalLogs'] as List<dynamic>).any(
        (row) => row['id'] == 'm03-w1-copy-technical'), isTrue);
    expect((report['auditLogs'] as List<dynamic>).any(
        (row) => row['entityId'] == 'm03-w1-copy-audit'), isTrue);
    expect(report['store'], isA<Map<String, dynamic>>());
  });
}
