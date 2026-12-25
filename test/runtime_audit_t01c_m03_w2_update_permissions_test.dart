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
    'M03 settings-view actor can start an installer download',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-view-only',
          fullName: 'M03 update view-only actor',
          username: 'm03-update-view-only',
          passwordHash: '',
          roleId: 'm03-update-view-only',
        ),
        currentRole: 'M03 update view-only actor',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requestReceived = Completer<void>();
      final responseCompleted = Completer<void>();
      server.listen((request) async {
        if (!requestReceived.isCompleted) requestReceived.complete();
        request.response.statusCode = HttpStatus.ok;
        request.response.contentLength = 8;
        request.response.add(<int>[77, 48, 51, 45, 65, 67, 67, 84]);
        await request.response.close();
        if (!responseCompleted.isCompleted) responseCompleted.complete();
      });

      final fileName = 'm03-permission-update-${DateTime.now().microsecondsSinceEpoch}.exe';
      final installer = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$fileName',
      );
      addTearDown(() {
        if (installer.existsSync()) installer.deleteSync();
        AppUpdateService.status.value = const AppUpdateUiState();
      });
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9904,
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
      expect(fixture.store.security.hasPermission(AppPermission.settingsView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage), isFalse);
      await tester.tap(find.text(tr.text('about_ventio')).first);
      await tester.pumpAndSettle();
      final download = find.widgetWithText(FilledButton, tr.text('install_update'));
      expect(tester.widget<FilledButton>(download).onPressed, isNotNull);
      await tester.tap(download);
      await tester.pump();

      await tester.runAsync(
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

      expect(AppUpdateService.status.value.downloadedInstallerPath, installer.path);
      expect(installer.existsSync(), isTrue);
    },
    skip: !Platform.isWindows,
  );
}
