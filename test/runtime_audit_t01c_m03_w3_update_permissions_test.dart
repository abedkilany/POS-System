import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 settings-view actor can access the update-check action',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-update-settings-viewer',
          fullName: 'M03 update settings viewer',
          username: 'm03-update-settings-viewer',
          passwordHash: '',
          roleId: 'm03-update-settings-viewer',
        ),
        currentRole: 'm03-update-settings-viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      expect(fixture.store.security.hasPermission(AppPermission.settingsView),
          isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage),
          isFalse);
      await tester.tap(find.text(tr.text('about_ventio')));
      await tester.pumpAndSettle();

      final checkAction = find.widgetWithText(
        FilledButton,
        tr.text('check_for_updates'),
      );
      expect(checkAction, findsOneWidget);
      expect(tester.widget<FilledButton>(checkAction).onPressed, isNotNull);
    },
  );

  testWidgets(
    'M03 unsupported native update check clears stale download metadata',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const recordKey = 'ventio_update_download_record_v1';
      await LocalDatabaseService.setString(recordKey, 'stale M03 fixture');

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('about_ventio')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('check_for_updates')));
      await tester.pumpAndSettle();

      final recordRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(recordKey)],
      ).getSingle();
      expect(recordRows.read<int>('row_count'), 0);
      expect(find.text(tr.text('you_are_up_to_date')), findsOneWidget);
    },
    skip: Platform.isWindows
        ? 'Avoid a live Windows update manifest request.'
        : false,
  );
}
