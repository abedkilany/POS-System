import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('M03 backup-export actor cannot rebuild client from Host',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    addTearDown(fixture.close);
    m03UseWideView(tester);
    await tester.runAsync(() => fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w2-rebuild-viewer',
        fullName: 'M03 settings viewer',
        username: 'm03-w2-rebuild-viewer',
        passwordHash: '',
        roleId: 'm03-w2-rebuild-viewer',
      ),
      currentRole: 'M03 settings viewer',
      permissions: const <String>{AppPermission.backupExport},
      rememberLogin: false,
    ));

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
    final backups = find.text(tr.text('settings_backups'));
    expect(backups, findsOneWidget);
    await tester.tap(backups);
    await tester.pumpAndSettle();

    final rebuild =
        find.widgetWithText(FilledButton, tr.text('rebuild_from_host'));
    expect(rebuild, findsOneWidget);
    expect(tester.widget<FilledButton>(rebuild).onPressed, isNull);
    await tester.tap(rebuild, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(fixture.store.security.hasPermission(AppPermission.backupExport),
        isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.syncManage),
        isFalse);
  });
}
