import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-038 displayed export preserves an empty filtered result',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-diagnostics-empty-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.pumpWidget(m03App(DiagnosticsPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );

    await tester.enterText(find.byType(TextField), 'm03-no-matching-record');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text(tr.text('no_technical_logs_found')), findsOneWidget);

    final output = File('${directory.path}/displayed.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip(tr.text('download_displayed_data')));
      await m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();
    expect(picker.requests, hasLength(1));
    final report = await m03ReadWrittenJson(output) as Map<String, dynamic>;
    expect(report['filters'], {
      'search': 'm03-no-matching-record',
      'area': '',
      'level': '',
      'entityType': '',
    });
    expect(report['technicalLogs'], isEmpty);
    expect(report['auditLogs'], isEmpty);
  });
}
