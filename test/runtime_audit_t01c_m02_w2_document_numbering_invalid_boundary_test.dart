import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/store_profile.dart';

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
    'AUD-T01C-M02-W2-SET-012-I-01 blank document prefixes restore exact defaults',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(_settingsPage(store));
      await tester.pumpAndSettle();
      final labels = AppLocalizations.of(
        tester.element(find.byType(SettingsPage)),
      );
      await tester.tap(find.text(labels.text('settings_documents')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, labels.text('edit')));
      await tester.pumpAndSettle();

      for (final fieldLabel in <String>[
        'invoice_prefix',
        'quote_prefix',
        'purchase_prefix',
        'delivery_note_prefix',
        'return_prefix',
      ]) {
        await tester.enterText(
          find.widgetWithText(TextField, labels.text(fieldLabel)),
          '',
        );
      }
      await tester.tap(find.text(labels.text('save')));
      await tester.pumpAndSettle();

      final expected = const DocumentNumberingSettings();
      expect(store.runtime.profile.documentNumbering.invoicePrefix,
          expected.invoicePrefix);
      expect(store.runtime.profile.documentNumbering.quotePrefix,
          expected.quotePrefix);
      expect(store.runtime.profile.documentNumbering.purchasePrefix,
          expected.purchasePrefix);
      expect(store.runtime.profile.documentNumbering.deliveryNotePrefix,
          expected.deliveryNotePrefix);
      expect(store.runtime.profile.documentNumbering.returnPrefix,
          expected.returnPrefix);
      final durableRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durableProfile = StoreProfile.fromJson(
        jsonDecode(durableRow.read<String>('value')) as Map<String, dynamic>,
      );
      expect(durableProfile.documentNumbering.invoicePrefix,
          expected.invoicePrefix);
      expect(durableProfile.documentNumbering.quotePrefix,
          expected.quotePrefix);
      expect(durableProfile.documentNumbering.purchasePrefix,
          expected.purchasePrefix);
      expect(durableProfile.documentNumbering.deliveryNotePrefix,
          expected.deliveryNotePrefix);
      expect(durableProfile.documentNumbering.returnPrefix,
          expected.returnPrefix);
    },
  );
}
