import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-SET-010 selecting Arabic requests the Arabic locale',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-language-settings-viewer',
          fullName: 'Language settings viewer',
          username: 'm02-w1-language-settings-viewer',
          passwordHash: '',
          roleId: 'm02-w1-language-settings-viewer',
          extraPermissions: <String>{AppPermission.settingsView},
        ),
        currentRole: 'm02-w1-language-settings-viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      Locale? requestedLocale;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Scaffold(
            body: SettingsPage(
              onLocaleChanged: (locale) => requestedLocale = locale,
              onThemeModeChanged: (_) {},
              themeMode: ThemeMode.system,
              store: store,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      expect(find.text(tr.text('language')), findsOneWidget);
      await tester.tap(find.text(tr.text('language_arabic')));
      await tester.pumpAndSettle();

      expect(requestedLocale, const Locale('ar'));
    },
  );
}
