import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settingsPage(AppStore store) => MaterialApp(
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
    'AUD-T01C-M02-W2 negative stock and cash controls deny restricted settings edits',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w2-settings-viewer',
          fullName: 'M02 W2 Settings Viewer',
          username: 'm02_w2_settings_viewer',
          passwordHash: '',
          roleId: 'viewer',
        ),
        currentRole: 'viewer',
        permissions: const <String>{},
        rememberLogin: false,
      );
      final db = SqliteMigrationManager.database!;
      final profileBefore = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await tester.pumpWidget(_settingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final stockToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_stock'),
      );
      final cashToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      expect(tester.widget<SwitchListTile>(stockToggle).onChanged, isNull);
      expect(tester.widget<SwitchListTile>(cashToggle).onChanged, isNull);
      await expectLater(
        store.runtime.updateStoreProfile(
          store.runtime.profile.copyWith(allowNegativeStock: true),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        store.runtime.updateStoreProfile(
          store.runtime.profile.copyWith(allowNegativeCashBalance: true),
        ),
        throwsA(isA<StateError>()),
      );

      final profileAfter = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final eventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(profileAfter.read<String>('value'), profileBefore.read<String>('value'));
      expect(eventsAfter.read<int>('n'), eventsBefore.read<int>('n'));
      expect(store.runtime.profile.allowNegativeStock, isFalse);
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-014-I-01 malformed persisted stock policy renders disabled',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final malformedProfile = store.runtime.profile.toJson()
        ..['allowNegativeStock'] = 'true';
      await LocalDatabaseService.setString(
        'store_profile_v5',
        jsonEncode(malformedProfile),
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.profile.allowNegativeStock, isFalse);

      final db = SqliteMigrationManager.database!;
      final persistedRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(persistedRow.read<String>('value')) as Map<String, dynamic>;
      expect(persistedProfile['allowNegativeStock'], 'true');

      await tester.pumpWidget(_settingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final stockToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_stock'),
      );
      expect(tester.widget<SwitchListTile>(stockToggle).value, isFalse);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-007-I-01 zero exchange rate leaves profile unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final cachedBefore = jsonEncode(store.runtime.profile.toJson());
      final beforeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeProfile = beforeRow.read<String>('value');
      final beforeEvents = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await tester.pumpWidget(_settingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_currency_pricing')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('add_exchange_rate')));
      await tester.pumpAndSettle();
      final rateField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('exchange_rate'),
      );
      await tester.enterText(rateField, '0');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(jsonEncode(store.runtime.profile.toJson()), cachedBefore);
      final afterRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final afterEvents = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(afterRow.read<String>('value'), beforeProfile);
      expect(afterEvents.read<int>('n'), beforeEvents.read<int>('n'));
    },
  );
}
