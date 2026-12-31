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

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar'), Locale('fr')],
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
    'M02-W1 currency dialog rejects short code and clamps decimal bounds',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-currency-boundary-manager',
          fullName: 'Currency boundary manager',
          username: 'm02-w1-currency-boundary-manager',
          passwordHash: '',
          roleId: 'm02-w1-currency-boundary-manager',
        ),
        currentRole: 'm02-w1-currency-boundary-manager',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_currency_pricing')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(
        FilledButton,
        tr.text('add_currency'),
      ));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(5));
      final profileBeforeShortCode = store.runtime.profile.toJson();
      await tester.enterText(fields.at(0), 'AB');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.widget<TextFormField>(fields.at(0)).controller?.text, 'AB');
      expect(store.runtime.profile.currencyByCode('AB'), isNull);
      final persistedAfterShortCode = await SqliteMigrationManager
          .database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(
        jsonDecode(persistedAfterShortCode.read<String>('value')),
        profileBeforeShortCode,
      );

      await tester.enterText(fields.at(0), 'XYZ');
      await tester.enterText(fields.at(1), '   ');
      await tester.enterText(fields.at(2), '   ');
      await tester.enterText(fields.at(3), '99');
      await tester.enterText(fields.at(4), '99');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final currency = store.runtime.profile.currencyByCode('XYZ');
      expect(currency, isNotNull);
      expect(currency!.name, 'XYZ');
      expect(currency.symbol, 'XYZ');
      expect(currency.decimalPlaces, 6);
      expect(currency.cashDecimalPlaces, 6);
      final persistedRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(persistedRow.read<String>('value')) as Map<String, dynamic>;
      final persistedCurrency = (persistedProfile['currencies'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .singleWhere((row) => row['code'] == 'XYZ');
      expect(persistedCurrency['name'], 'XYZ');
      expect(persistedCurrency['symbol'], 'XYZ');
      expect(persistedCurrency['decimalPlaces'], 6);
      expect(persistedCurrency['cashDecimalPlaces'], 6);
    },
  );
}
