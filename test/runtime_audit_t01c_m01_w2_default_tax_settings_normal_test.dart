import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-ACC016-NORMAL authorized actor saves VAT rate and default tax profile from Accounting settings',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-acc016-authorized-accountant',
          fullName: 'Authorized tax settings accountant',
          username: 'm01-w2-acc016-authorized-accountant',
          passwordHash: '',
          roleId: 'm01-w2-acc016-accounting-manager',
        ),
        currentRole: 'Authorized tax settings accountant',
        permissions: const <AppPermission>{
          AppPermission.accountingView,
          AppPermission.accountingManage,
        },
        rememberLogin: false,
      );
      final database = SqliteMigrationManager.database!;

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('settings')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final vatRate = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('vat_rate_percent'),
      );
      expect(vatRate, findsOneWidget);
      await tester.enterText(vatRate, '13.5');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final vatRow = await database.customSelect(
        "SELECT value FROM accounting_settings "
        "WHERE key = 'default_vat_rate_percent'",
      ).getSingle();
      expect(double.parse(vatRow.read<String>('value')), 13.5);
      final profileRowAfterRate = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final profileAfterRate =
          jsonDecode(profileRowAfterRate.read<String>('value'))
              as Map<String, dynamic>;
      expect(profileAfterRate['defaultTaxProfileId'], TaxProfile.standardId);
      final standardAfterRate = (profileAfterRate['taxProfiles'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((profile) => profile['id'] == TaxProfile.standardId);
      expect((standardAfterRate['ratePercent'] as num).toDouble(), 13.5);

      final defaultProfile = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('default_tax_profile'),
      );
      expect(defaultProfile, findsOneWidget);
      final profileSelector =
          tester.widget<DropdownButtonFormField<String>>(defaultProfile);
      expect(profileSelector.onChanged, isNotNull);
      await tester.tap(defaultProfile);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final zeroRatedChoice = find.text('Zero-rated (VAT-ZR)');
      expect(zeroRatedChoice, findsOneWidget);
      await tester.tap(zeroRatedChoice);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final profileRowAfterSelection = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final persistedProfile =
          jsonDecode(profileRowAfterSelection.read<String>('value'))
              as Map<String, dynamic>;
      expect(persistedProfile['defaultTaxProfileId'], TaxProfile.zeroRatedId);
      final standardProfile = (persistedProfile['taxProfiles'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((profile) => profile['id'] == TaxProfile.standardId);
      expect((standardProfile['ratePercent'] as num).toDouble(), 13.5);
      final selectedProfile = (persistedProfile['taxProfiles'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((profile) => profile['id'] == TaxProfile.zeroRatedId);
      expect(selectedProfile['treatment'], 'zero_rated');
      expect(tester.takeException(), isNull);
    },
  );
}
