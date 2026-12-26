import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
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
    'AUD-T01C-M02-W1-SET-015-PH-01 Settings toggle writes exact policy rows',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-negative-cash-editor',
          fullName: 'Negative cash editor',
          username: 'm02-w1-negative-cash-editor',
          passwordHash: '',
          roleId: 'm02-w1-negative-cash-editor-role',
        ),
        currentRole: 'Negative cash editor',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      final db = SqliteMigrationManager.database!;
      final before = store.runtime.profile.allowNegativeCashBalance;
      expect(AccountingService.allowNegativeCashBalance, before);

      await tester.pumpWidget(_localizedSettingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final policyToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      expect(tester.widget<SwitchListTile>(policyToggle).value, before);
      expect(tester.widget<SwitchListTile>(policyToggle).onChanged, isNotNull);
      await tester.tap(policyToggle);
      await tester.pumpAndSettle();

      final expected = !before;
      expect(store.runtime.profile.allowNegativeCashBalance, expected);
      expect(AccountingService.allowNegativeCashBalance, expected);
      final settingsRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durableProfile = jsonDecode(settingsRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(durableProfile['allowNegativeCashBalance'], expected);
      final mirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final mirrorProfile = jsonDecode(mirrorRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(mirrorProfile['allowNegativeCashBalance'], expected);
      expect(mirrorProfile, durableProfile);

      final latestEvent = await db.customSelect(
        """SELECT payload_json FROM sync_events
           WHERE entity_type = 'store_profile' AND entity_id = 'store'
             AND operation = 'update'
           ORDER BY sequence DESC LIMIT 1""",
      ).getSingle();
      final eventPayload =
          jsonDecode(latestEvent.read<String>('payload_json'))
              as Map<String, dynamic>;
      expect(eventPayload['allowNegativeCashBalance'], expected);
    },
  );
}
