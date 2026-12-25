import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 backup-export-only actor cannot download the recovery identity file',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final picker = M03SavePicker(null);
      m03UsePicker(picker);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-recovery-export-only',
          fullName: 'M03 backup export actor',
          username: 'm03-recovery-export-only',
          passwordHash: '',
          roleId: 'm03-recovery-export-only',
        ),
        currentRole: 'm03-recovery-export-only',
        permissions: const <String>{AppPermission.backupExport},
        rememberLogin: false,
      );

      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final download = find.widgetWithText(
        OutlinedButton,
        tr.text('download_recovery_file'),
      );

      expect(fixture.store.security.hasPermission(AppPermission.backupExport), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.backupRestore), isFalse);
      expect(fixture.store.security.hasPermission(AppPermission.backupManage), isFalse);
      expect(download, findsOneWidget);
      expect(tester.widget<OutlinedButton>(download).onPressed, isNull);
      await tester.tap(download);
      await tester.pumpAndSettle();
      expect(picker.requests, isEmpty);
    },
  );
}
