import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('M03 sync-view actor cannot run Sync now', (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(syncMode: SyncMode.lanOnly),
    ))!;
    addTearDown(fixture.close);
    await tester.runAsync(() => fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w2-sync-viewer',
        fullName: 'M03 sync viewer',
        username: 'm03-w2-sync-viewer',
        passwordHash: '',
        roleId: 'm03-w2-sync-viewer',
      ),
      currentRole: 'M03 sync viewer',
      permissions: const <String>{
        AppPermission.settingsView,
        AppPermission.syncView,
      },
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
    await tester.tap(find.text(tr.text('sync')));
    await tester.pumpAndSettle();

    final syncNow = find.widgetWithText(FilledButton, tr.text('sync_now'));
    expect(syncNow, findsOneWidget);
    expect(tester.widget<FilledButton>(syncNow).onPressed, isNull);
    await tester.tap(syncNow, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.textContaining(tr.text('sync_completed')), findsNothing);
    expect(fixture.store.security.hasPermission(AppPermission.syncView), isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isFalse);
  });
}
