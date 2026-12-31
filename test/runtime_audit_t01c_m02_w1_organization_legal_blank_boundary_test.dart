import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _localizedSettingsPage(AppStore store) => MaterialApp(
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
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SET-004-I-01 whitespace legal name trims and falls back to store name',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final initialProfile = store.runtime.profile;
      final existingName = initialProfile.name;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-legal-details-editor',
          fullName: 'Legal details editor',
          username: 'm02-w1-legal-details-editor',
          passwordHash: '',
          roleId: 'm02-w1-legal-details-editor-role',
        ),
        currentRole: 'Legal details editor',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedSettingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final legalCard = find.ancestor(
        of: find.text(tr.text('organization_legal_desc')),
        matching: find.byType(Card),
      );
      expect(legalCard, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: legalCard,
          matching: find.widgetWithText(FilledButton, tr.text('edit')),
        ),
      );
      await tester.pumpAndSettle();

      final legalNameField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('legal_name'),
      );
      await tester.enterText(legalNameField, '   ');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(store.runtime.profile.legalName, isEmpty);
      expect(store.runtime.profile.name, existingName);
      final persistedProfileRow = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(persistedProfileRow.read<String>('value'))
              as Map<String, dynamic>;
      expect(persistedProfile['legalName'], isEmpty);
      expect(persistedProfile['name'], existingName);

      final updatedLegalCard = find.ancestor(
        of: find.text(tr.text('legal_name')),
        matching: find.byType(Card),
      );
      expect(updatedLegalCard, findsOneWidget);
      expect(find.descendant(of: updatedLegalCard, matching: find.text(existingName)),
          findsOneWidget);
    },
  );
}
