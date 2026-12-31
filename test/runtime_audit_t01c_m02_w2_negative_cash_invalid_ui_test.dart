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
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-SET-015-I-02 malformed persisted cash policy renders safe Settings value',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      await AccountingService.createCashLocation(
        name: 'W2 invalid policy drawer',
        type: 'cash_drawer',
        code: 'W2-INVALID-POLICY',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      final cashRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'W2-INVALID-POLICY'",
      ).getSingle();
      final cashId = cashRow.read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: cashId,
        amount: 10,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(allowNegativeCashBalance: true),
      );

      final db = SqliteMigrationManager.database!;
      final profileBeforeMutation = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final malformed = jsonDecode(profileBeforeMutation.read<String>('value'))
          as Map<String, dynamic>;
      malformed['allowNegativeCashBalance'] = 'true';
      final raw = jsonEncode(malformed);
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
          roleId: 'w2-negative-cash-settings-manager',
          extraPermissions: const <String>{
            AppPermission.settingsView,
            AppPermission.settingsManage,
          },
        ),
        currentRole: 'W2 Negative Cash Settings Manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.settingsManage,
        },
        rememberLogin: false,
      );

      final cashBalanceBefore = (await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(cashId)],
      ).getSingle()).read<double>('current_balance');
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
      await tester.tap(find.text(tr.text('settings_general')).first);
      await tester.pumpAndSettle();
      final policyTitle = find.text(tr.text('allow_negative_cash_balance'));
      await tester.scrollUntilVisible(
        policyTitle,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      final policySwitch = find.ancestor(
        of: policyTitle,
        matching: find.byType(SwitchListTile),
      );
      expect(policySwitch, findsOneWidget);
      expect(tester.widget<SwitchListTile>(policySwitch).value, isFalse);
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      expect(AccountingService.allowNegativeCashBalance, isFalse);

      final persisted = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final compatibilityMirror = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(persisted.read<String>('value'), raw);
      expect(compatibilityMirror.read<String>('value'), raw);
      await expectLater(
        AccountingService.ensureCashOutflowAllowed(
          cashLocationId: cashId,
          amount: 25,
        ),
        throwsStateError,
      );
      expect(
        (await db.customSelect(
          'SELECT current_balance FROM cash_locations WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(cashId)],
        ).getSingle()).read<double>('current_balance'),
        cashBalanceBefore,
      );
    },
  );
}
