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
    'M03 Settings download registers a completed local installer — AUX-002.normal Settings download registers the exact local installer',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestReceived = Completer<HttpRequest>();
      final responseCompleted = Completer<void>();
      server.listen((request) async {
        if (!requestReceived.isCompleted) requestReceived.complete(request);
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 8;
        request.response.add(<int>[77, 48, 51, 45, 85, 80, 68, 84]);
        await request.response.close();
        if (!responseCompleted.isCompleted) responseCompleted.complete();
      });

      final fileName = 'm03-local-update-${DateTime.now().microsecondsSinceEpoch}.exe';
      final installerArtifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9901,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: 8,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
      addTearDown(() {
        if (installerArtifact.existsSync()) installerArtifact.deleteSync();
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

      final request = await tester.runAsync(
        () => requestReceived.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(
        () => responseCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (AppUpdateService.status.value.downloadedInstallerPath == null &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();

      final installerPath = AppUpdateService.status.value.downloadedInstallerPath;
      expect(installerPath, isNotNull);
      final requiredInstallerPath = installerPath!;
      expect(request!.uri.path, '/$fileName');
      expect(File(requiredInstallerPath).existsSync(), isTrue);
      final writtenBytes = await tester.runAsync(
        () => File(requiredInstallerPath).readAsBytes(),
      );
      expect(writtenBytes, <int>[77, 48, 51, 45, 85, 80, 68, 84]);
      expect(AppUpdateService.status.value.downloading, isFalse);
      expect(
        find.widgetWithText(FilledButton, tr.text('update_now')),
        findsOneWidget,
      );

      AppUpdateService.status.value = const AppUpdateUiState();
      final reopenedPath = await tester.runAsync(
        () => AppUpdateService().getDownloadedInstallerPath(update),
      );
      expect(reopenedPath, installerPath);
      expect(File(reopenedPath!).existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
