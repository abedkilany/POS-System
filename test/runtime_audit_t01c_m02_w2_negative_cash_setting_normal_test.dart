import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';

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
    'AUD-T01C-M02-W2-SET-015-N-01 Settings enables negative cash balance policy',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(_settingsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(tr.text('settings_general')));
      await tester.pumpAndSettle();
      final setting = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      await tester.ensureVisible(setting);
      expect(tester.widget<SwitchListTile>(setting).value, isFalse);
      await tester.tap(setting);
      await tester.pumpAndSettle();

      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      final db = SqliteMigrationManager.database!;
      final storedRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final stored = jsonDecode(storedRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(stored['allowNegativeCashBalance'], isTrue);
      final event = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      ).getSingle();
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['allowNegativeCashBalance'], isTrue);
    },
  );
}
