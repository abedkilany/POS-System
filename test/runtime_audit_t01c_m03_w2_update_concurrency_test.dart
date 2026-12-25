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
    'M03 concurrent installer download taps create one transfer',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestReceived = Completer<void>();
      final releaseResponse = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        requests += 1;
        if (!requestReceived.isCompleted) requestReceived.complete();
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 8;
        request.response.add(<int>[77, 48, 51, 45, 67, 79, 78, 67]);
        await request.response.flush();
        await releaseResponse.future;
        await request.response.close();
      });

      final fileName = 'm03-concurrent-update-${DateTime.now().microsecondsSinceEpoch}.exe';
      final installer = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      addTearDown(() {
        if (installer.existsSync()) installer.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9905,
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
      final download = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, tr.text('install_update')),
      );
      download.onPressed!();
      download.onPressed!();
      await tester.pump();

      await tester.runAsync(
        () => requestReceived.future.timeout(const Duration(seconds: 5)),
      );
      expect(requests, 1);
      expect(AppUpdateService.status.value.downloading, isTrue);
      releaseResponse.complete();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (AppUpdateService.status.value.downloadedInstallerPath == null &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      expect(requests, 1);
      expect(AppUpdateService.status.value.downloadedInstallerPath, installer.path);
      expect(installer.existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
