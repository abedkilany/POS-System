import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-SET-022-I-03 invalid persisted financial defaults render safe editor values',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final malformed = store.runtime.profile.toJson();
      malformed['baseCurrency'] = 'NO-SUCH-CURRENCY';
      malformed['defaultProductCurrency'] = 'NO-SUCH-CURRENCY';
      malformed['defaultSaleInvoiceCurrency'] = 'NO-SUCH-CURRENCY';
      malformed['defaultSalePaymentCurrency'] = 'NO-SUCH-CURRENCY';
      final raw = jsonEncode(malformed);
      final db = SqliteMigrationManager.database!;
      await db.customStatement(
        "UPDATE settings SET value = ? WHERE key = 'store_profile_v5'",
        <Object?>[raw],
      );
      await db.customStatement(
        "UPDATE local_key_values SET value = ? WHERE key = 'store_profile_v5'",
        <Object?>[raw],
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      await store.security.applySessionUser(
        activeUser: store.security.activeUser!.copyWith(
          roleId: 'w2-financial-defaults-manager',
          extraPermissions: const <String>{
            AppPermission.settingsView,
            AppPermission.settingsManage,
          },
        ),
        currentRole: 'W2 Financial Defaults Manager',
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

      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_currency_pricing')).first);
      await tester.pumpAndSettle();
      final financialTitle = find.text(tr.text('currencies_pricing'));
      expect(financialTitle, findsOneWidget);
      final financialCard = find.ancestor(
        of: financialTitle,
        matching: find.byType(Card),
      ).first;
      final editButton = find.descendant(
        of: financialCard,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      final currencyFields = find.descendant(
        of: dialog,
        matching: find.byType(DropdownButtonFormField<String>),
      );
      expect(currencyFields, findsNWidgets(5));
      expect(
        tester.widget<DropdownButtonFormField<String>>(currencyFields.at(0))
            .initialValue,
        'USD',
      );
      for (final index in <int>[2, 3, 4]) {
        expect(
          tester.widget<DropdownButtonFormField<String>>(
                  currencyFields.at(index))
              .initialValue,
          'USD',
        );
      }
      expect(find.text('NO-SUCH-CURRENCY'), findsNothing);

      final persisted = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final compatibilityMirror = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(persisted.read<String>('value'), raw);
      expect(compatibilityMirror.read<String>('value'), raw);
    },
  );
}
