import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Copy report handles empty diagnostic log collections',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await fixture.database.customStatement('DELETE FROM app_logs');
    await fixture.database.customStatement('DELETE FROM audit_logs');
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

    expect(report['technicalLogs'], isEmpty);
    expect(report['auditLogs'], isEmpty);
    expect(report['maintenance'], isA<Map<String, dynamic>>());
    expect(report['store'], isA<Map<String, dynamic>>());
  });
}
