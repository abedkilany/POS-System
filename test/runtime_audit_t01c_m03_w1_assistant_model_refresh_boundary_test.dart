import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('model refresh reports the missing API key boundary',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await tester.pumpWidget(
      m03App(AssistantProviderSettingsPage(store: fixture.store)),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantProviderSettingsPage)),
    );
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('assistant_models_refresh')),
    );
    await tester.pumpAndSettle();

    expect(find.text(tr.text('assistant_missing_api_key')), findsOneWidget);
    expect(find.text(tr.text('assistant_models_loaded')), findsNothing);
  });

  testWidgets('backup-only actor cannot reach assistant model refresh',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-backup-only-user',
        fullName: 'M03 backup-only user',
        username: 'm03-w1-backup-only-user',
        passwordHash: '',
        roleId: 'm03-w1-backup-only-user',
      ),
      currentRole: 'm03-w1-backup-only-user',
      permissions: const <String>{AppPermission.backupExport},
      rememberLogin: false,
    );
    m03UseWideView(tester);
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

    expect(find.text(tr.text('assistant_settings_title')), findsNothing);
    expect(find.text(tr.text('assistant_models_refresh')), findsNothing);
  });
}
