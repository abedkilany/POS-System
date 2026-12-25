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
    'M03 updater cancel clears stale downloading state without a callback',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final update = AppUpdateInfo(
        version: '99.0.0',
        build: 9900,
        windowsUrl: 'http://127.0.0.1:1/unused-installer.exe',
        sizeBytes: 1024,
      );
      AppUpdateService.status.value = AppUpdateUiState(
        latest: update,
        downloading: true,
        downloadProgress: 0.37,
      );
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
      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(AppUpdateService.status.value.downloading, isTrue);

      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();

      expect(AppUpdateService.status.value.downloadedInstallerPath, isNull);
      expect(AppUpdateService.status.value.downloading, isTrue);
      expect(
        find.widgetWithText(FilledButton, tr.text('install_update')),
        findsOneWidget,
      );
    },
    skip: !Platform.isWindows,
  );
}
