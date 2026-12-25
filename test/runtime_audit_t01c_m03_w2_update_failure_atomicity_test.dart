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
    'M03 rejected installer response leaves no registered download',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestCompleted = Completer<void>();
      server.listen((request) async {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        request.response.write('M03 injected download failure');
        await request.response.close();
        if (!requestCompleted.isCompleted) requestCompleted.complete();
      });

      final fileName = 'm03-rejected-update-${DateTime.now().microsecondsSinceEpoch}.exe';
      final partialArtifact = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      addTearDown(() {
        if (partialArtifact.existsSync()) partialArtifact.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9902,
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: 1024,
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
        () => requestCompleted.future.timeout(const Duration(seconds: 5)),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(find.textContaining('503'), findsOneWidget);
      expect(partialArtifact.existsSync(), isTrue);
      expect(partialArtifact.lengthSync(), 0);
    },
    skip: !Platform.isWindows,
  );
}
