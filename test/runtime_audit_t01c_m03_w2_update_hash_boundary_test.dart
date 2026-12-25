import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 updater rejects a completed installer with the wrong digest',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final responseCompleted = Completer<void>();
      server.listen((request) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 8;
        request.response.add(<int>[77, 48, 51, 45, 85, 80, 68, 84]);
        await request.response.close();
        if (!responseCompleted.isCompleted) responseCompleted.complete();
      });

      final fileName = 'm03-bad-digest-${DateTime.now().microsecondsSinceEpoch}.exe';
      final candidateFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      addTearDown(() {
        if (candidateFile.existsSync()) candidateFile.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9903,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sha256: List<String>.filled(64, '0').join(),
        sizeBytes: 8,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);

      m03UseWideView(tester);
      await tester.pumpWidget(
        m03App(
          SettingsPage(
            store: fixture.store,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('install_update')));
      await tester.pump();

      await tester.runAsync(
        () => responseCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(
        AppUpdateService.status.value.lastError,
        contains('integrity verification'),
      );
      expect(candidateFile.existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );
}
