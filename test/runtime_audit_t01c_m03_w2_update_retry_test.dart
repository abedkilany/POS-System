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
    'M03 retrying one release replaces its failed partial installer',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstResponseCompleted = Completer<void>();
      final secondResponseCompleted = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        requests += 1;
        if (requests == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.write('M03 first installer attempt failed');
          await request.response.close();
          if (!firstResponseCompleted.isCompleted) {
            firstResponseCompleted.complete();
          }
          return;
        }
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 8;
        request.response.add(<int>[77, 48, 51, 45, 82, 69, 84, 82]);
        await request.response.close();
        if (!secondResponseCompleted.isCompleted) {
          secondResponseCompleted.complete();
        }
      });

      final fileName = 'm03-retry-update-${DateTime.now().microsecondsSinceEpoch}.exe';
      final installer = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      addTearDown(() {
        if (installer.existsSync()) installer.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9906,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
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
        () => firstResponseCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      expect(find.textContaining('503'), findsOneWidget);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);

      await tester.tap(find.widgetWithText(FilledButton, tr.text('install_update')));
      await tester.pump();
      await tester.runAsync(
        () => secondResponseCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (AppUpdateService.status.value.downloadedInstallerPath == null &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      expect(requests, 2);
      expect(AppUpdateService.status.value.downloadedInstallerPath, installer.path);
      expect(await tester.runAsync(installer.readAsBytes), <int>[77, 48, 51, 45, 82, 69, 84, 82]);
      AppUpdateService.status.value = const AppUpdateUiState();
      final recoveredPath = await tester.runAsync(
        () => AppUpdateService().getDownloadedInstallerPath(update),
      );
      expect(recoveredPath, installer.path);
    },
    skip: !Platform.isWindows,
  );
}
