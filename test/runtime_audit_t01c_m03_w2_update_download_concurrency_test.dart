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
    'M03 updater admits one in-flight download for the selected release',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestReceived = Completer<void>();
      final releaseResponse = Completer<void>();
      final responseCompleted = Completer<void>();
      var requests = 0;
      server.listen((request) async {
        requests++;
        if (!requestReceived.isCompleted) requestReceived.complete();
        await releaseResponse.future;
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 9;
        request.response.add(const <int>[77, 48, 51, 45, 79, 78, 69, 45, 49]);
        await request.response.close();
        if (!responseCompleted.isCompleted) responseCompleted.complete();
      });

      final fileName =
          'm03-update-concurrency-${DateTime.now().microsecondsSinceEpoch}.exe';
      final artifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9904,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: 9,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
      addTearDown(() async {
        await AppUpdateService().clearDownloadedUpdate();
        AppUpdateService.status.value = const AppUpdateUiState();
        if (await artifact.exists()) await artifact.delete();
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

      final action = find.widgetWithText(
        FilledButton,
        tr.text('install_update'),
      );
      expect(action, findsOneWidget);
      final download = tester.widget<FilledButton>(action).onPressed!;
      download();
      download();
      await tester.runAsync(
        () => requestReceived.future.timeout(const Duration(seconds: 5)),
      );
      await tester.pump();
      expect(requests, 1);
      expect(AppUpdateService.status.value.downloading, isTrue);
      expect(find.text(tr.text('cancel')), findsOneWidget);

      releaseResponse.complete();
      await tester.runAsync(
        () => responseCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(AppUpdateService.status.value.downloadedInstallerPath, artifact.path);
      expect(artifact.existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
