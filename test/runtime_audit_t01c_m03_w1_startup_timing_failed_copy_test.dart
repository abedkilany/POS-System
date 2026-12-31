import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/startup_timing_service.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'startup timing copy preserves failed measurement status and detail',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      m03UseWideView(tester);
      final label =
          'M03 AUX-043 failed timing ${DateTime.now().microsecondsSinceEpoch}';
      const failureDetail = 'injected failed timing detail';
      await expectLater(
        StartupTimingService.measure<void>(
          label,
          () async => throw StateError(failureDetail),
          category: 'm03_aux043_invalid_boundary',
        ),
        throwsA(isA<StateError>()),
      );

      final clipboard = Completer<String>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<Object?, Object?>;
          clipboard.complete(args['text'] as String);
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
      await tester.tap(find.widgetWithText(TextButton, tr.text('copy')));
      await tester.pumpAndSettle();
      final report = await clipboard.future;

      final failedRecord = report
          .split('\n')
          .singleWhere((line) =>
              line.contains('m03_aux043_invalid_boundary :: $label'));
      expect(
        failedRecord,
        contains('status=failed | Bad state: $failureDetail'),
      );
      expect(failedRecord, isNot(contains('status=ok')));
      await fixture.close();
    },
  );
}
