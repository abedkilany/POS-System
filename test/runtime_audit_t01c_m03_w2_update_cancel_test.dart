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
    'M03 updater cancellation aborts a local installer download',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final downloadRequested = Completer<void>();
      final keepResponseOpen = Completer<void>();
      server.listen((request) async {
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 1024;
        request.response.add(List<int>.filled(16, 7));
        await request.response.flush();
        if (!downloadRequested.isCompleted) downloadRequested.complete();
        await keepResponseOpen.future;
        try {
          await request.response.close();
        } on Object {
          // Cancellation intentionally closed the client request first.
        }
      });

      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9900,
        windowsUrl: 'http://127.0.0.1:${server.port}/ventio-test-setup.exe',
        sizeBytes: 1024,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
      addTearDown(() {
        AppUpdateService.status.value = const AppUpdateUiState();
      });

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
        () => downloadRequested.future.timeout(const Duration(seconds: 5)),
      );
      expect(AppUpdateService.status.value.downloading, isTrue);
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();
      keepResponseOpen.complete();

      expect(AppUpdateService.status.value.downloading, isFalse);
      expect(AppUpdateService.status.value.downloadProgress, isNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(
        find.widgetWithText(FilledButton, tr.text('install_update')),
        findsOneWidget,
      );
    },
    skip: !Platform.isWindows,
  );
}
