import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. This exercises the settings dialog and checks the
// accepted boundary value in the durable store-profile row.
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
    'AUD-T01C-M02-W3-SET-005-I-02 currency decimal range is clamped through settings UI and persisted',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final labels = AppLocalizations.of(page);

      await tester.tap(find.text(labels.text('settings_currency_pricing')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, labels.text('add_currency')),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'KWD');
      await tester.enterText(fields.at(1), 'Kuwaiti Dinar');
      await tester.enterText(fields.at(2), 'KD');
      await tester.enterText(fields.at(3), '7');
      await tester.enterText(fields.at(4), '8');
      await tester.tap(find.widgetWithText(FilledButton, labels.text('save')));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final inMemory = store.runtime.profile.currencyByCode('KWD');
        expect(inMemory.decimalPlaces, 6);
        expect(inMemory.cashDecimalPlaces, 6);

        final row = await SqliteMigrationManager.database!.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('store_profile_v5'),
          ],
        ).getSingle();
        final persistedProfile =
            jsonDecode(row.read<String>('value')) as Map<String, dynamic>;
        final currencies = persistedProfile['currencies'] as List<dynamic>;
        final persistedKwd = currencies
            .cast<Map<String, dynamic>>()
            .singleWhere((item) => item['code'] == 'KWD');
        expect(persistedKwd['decimalPlaces'], 6);
        expect(persistedKwd['cashDecimalPlaces'], 6);
      });
    },
  );
}
