import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-SET-012-PH-02 Settings printer save persists exact invoice defaults',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: store.security.activeUser!.copyWith(
          roleId: 'w2-print-settings-manager',
          extraPermissions: const <String>{
            AppPermission.settingsView,
            AppPermission.settingsManage,
          },
        ),
        currentRole: 'W2 Print Settings Manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.settingsManage,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: store,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Printers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Print settings'), findsAtLeastNWidgets(1));
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      final expected = store.runtime.profile.printSettings
          .forDocument(PrintDocumentKeys.salesInvoice);
      expect(expected.format, PrintDocumentKeys.defaultFormatFor(
        PrintDocumentKeys.salesInvoice,
      ));
      expect(expected.printerId, isEmpty);
      expect(expected.directPrint, isFalse);
      expect(expected.copies, 1);

      final db = SqliteMigrationManager.database!;
      final authoritativeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final mirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final authoritative =
          jsonDecode(authoritativeRow.read<String>('value'))
              as Map<String, dynamic>;
      final mirror = jsonDecode(mirrorRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(authoritative, mirror);
      final printSettings = mirror['printSettings'] as Map<String, dynamic>;
      final documents = printSettings['documents'] as Map<String, dynamic>;
      final invoice = documents[PrintDocumentKeys.salesInvoice]
          as Map<String, dynamic>;
      expect(invoice['format'], expected.format);
      expect(invoice['printerId'], expected.printerId);
      expect(invoice['directPrint'], expected.directPrint);
      expect(invoice['copies'], expected.copies);
    },
  );
}
