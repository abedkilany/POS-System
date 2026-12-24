import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/diagnostics_page.dart';
import 'package:ventio/core/services/startup_timing_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('startup report save writes readable content to its returned file',
      () async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final support = Directory.systemTemp.createTempSync('m03-startup-report-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') {
        return support.path;
      }
      throw PlatformException(code: 'unexpected_method', message: call.method);
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      if (support.existsSync()) await support.delete(recursive: true);
    });

    final savedPath = await StartupTimingService.saveTextReport();

    expect(savedPath, isNotNull);
    final output = File(savedPath!);
    expect(await output.exists(), isTrue);
    expect(output.parent.path, '${support.path}/startup_reports');
    expect(await output.readAsString(), contains('Startup timing report'));
  });

  testWidgets('saved startup report remains readable after app and database reopen',
      (tester) async {
    final support = Directory.systemTemp.createTempSync('m03-report-restart-');
    final databaseFile = File('${support.path}/ventio.sqlite');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') {
        return support.path;
      }
      throw PlatformException(code: 'unexpected_method', message: call.method);
    });
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      if (support.existsSync()) await support.delete(recursive: true);
    });

    final first = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    m03UseWideView(tester);
    await tester.pumpWidget(m03App(DiagnosticsPage(store: first.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(DiagnosticsPage)),
    );
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(TextButton, tr.text('save')));
    });
    await tester.pumpAndSettle();

    final reportDirectory = Directory('${support.path}/startup_reports');
    final reportFile = reportDirectory.listSync().whereType<File>().single;
    final firstStoreId = first.store.runtime.identity.storeId;
    final firstContent = await reportFile.readAsString();
    await tester.pumpWidget(const SizedBox.shrink());
    await first.close();

    final reopened = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    expect(reopened.store.runtime.identity.storeId, firstStoreId);
    expect(await reportFile.exists(), isTrue);
    expect(await reportFile.readAsString(), firstContent);
    await reopened.close();
  });
}
