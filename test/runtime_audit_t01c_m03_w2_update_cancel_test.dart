import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/app_update_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 updater cancellation aborts a local installer download',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-cancel-view-only',
          fullName: 'M03 update cancel view-only actor',
          username: 'm03-update-cancel-view-only',
          passwordHash: '',
          roleId: 'm03-update-cancel-view-only',
        ),
        currentRole: 'M03 update cancel view-only actor',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final downloadRequested = Completer<void>();
      final keepResponseOpen = Completer<void>();
      final fileName =
          'm03-cancelled-setup-${DateTime.now().microsecondsSinceEpoch}.exe';
      final partialInstaller = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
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
        windowsUrl: 'http://127.0.0.1:${server.port}/$fileName',
        sizeBytes: 1024,
      );
      AppUpdateService.status.value = AppUpdateUiState(latest: update);
      addTearDown(() {
        if (partialInstaller.existsSync()) partialInstaller.deleteSync();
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
      expect(fixture.store.security.hasPermission(AppPermission.settingsView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage), isFalse);
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('install_update')));
      await tester.pump();

      await tester.runAsync(
        () => downloadRequested.future.timeout(const Duration(seconds: 5)),
      );
      expect(AppUpdateService.status.value.downloading, isTrue);
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while ((AppUpdateService.status.value.downloadProgress ?? 0) <= 0 &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      expect(AppUpdateService.status.value.downloadProgress, greaterThan(0));
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();
      keepResponseOpen.complete();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while ((!partialInstaller.existsSync() || partialInstaller.lengthSync() < 16) &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });

      expect(AppUpdateService.status.value.downloading, isFalse);
      expect(AppUpdateService.status.value.downloadProgress, isNull);
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(partialInstaller.existsSync(), isTrue);
      expect(
        await tester.runAsync(partialInstaller.readAsBytes),
        List<int>.filled(16, 7),
      );
      AppUpdateService.status.value = const AppUpdateUiState();
      final reopenedPath = await tester.runAsync(
        () => AppUpdateService().getDownloadedInstallerPath(update),
      );
      expect(reopenedPath, isNull);
      expect(
        find.widgetWithText(FilledButton, tr.text('install_update')),
        findsOneWidget,
      );
    },
    skip: !Platform.isWindows,
  );
}
