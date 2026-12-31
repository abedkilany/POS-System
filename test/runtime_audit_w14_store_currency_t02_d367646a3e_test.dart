// T02 targeted integration: 47e90c038d51b3ee7e4a2045a05d3631b8699b3c
// Original witness: test/runtime_audit_w14_store_currency_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);








  test('AUD-T01C-W14-SET-002-P-01 AUD-T01C-W14-SET-022-P-01 settings permission denies currency/default changes',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'audit-w14-viewer',
        fullName: 'Audit viewer',
        username: 'audit-w14-viewer',
        passwordHash: '',
        roleId: 'audit-w14-no-role',
      ),
      currentRole: 'audit-w14-no-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    final before = store.runtime.profile;
    final persistedBefore = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    final persistedProfileBefore = persistedBefore.read<String>('value');
    await expectLater(
      store.runtime.updateStoreProfile(before.copyWith(
        baseCurrency: 'LBP',
        defaultProductCurrency: 'LBP',
        defaultSaleInvoiceCurrency: 'LBP',
        defaultSalePaymentCurrency: 'LBP',
      )),
      throwsStateError,
    );
    expect(store.runtime.profile.baseCurrency, before.baseCurrency);
    expect(store.runtime.profile.defaultProductCurrency,
        before.defaultProductCurrency);
    expect(store.runtime.profile.defaultSaleInvoiceCurrency,
        before.defaultSaleInvoiceCurrency);
    expect(store.runtime.profile.defaultSalePaymentCurrency,
        before.defaultSalePaymentCurrency);
    expect(store.sync.changes.where((item) => item.entityType == 'store_profile'),
        isEmpty);
    final persistedAfter = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    expect(persistedAfter.read<String>('value'), persistedProfileBefore);
  });







  test(
    'AUD-T01C-W14-SET-002-S-01 AUD-T01C-W14-SET-003-S-01 AUD-T01C-W14-SET-004-S-01 AUD-T01C-W14-SET-005-S-01 AUD-T01C-W14-SET-008-S-01 AUD-T01C-W14-SET-022-S-01 store profile sync includes all settings payloads',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      const branch = OrganizationBranch(
        id: 'audit-w14-sync-all-branch', name: 'South Annex', code: 'S-02',
        address: 'Hill Road', phone: '555-222');
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(
          branches: const <OrganizationBranch>[branch],
          legalName: 'W14 Sync Legal',
          logoFileName: 'sync-logo.png',
          logoMimeType: 'image/png',
          logoDataBase64: 'c3luYy1sb2dv',
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'SYNC-I-',
            quotePrefix: 'SYNC-Q-',
            purchasePrefix: 'SYNC-P-',
            deliveryNotePrefix: 'SYNC-D-',
            returnPrefix: 'SYNC-R-',
          ),
          baseCurrency: 'USD',
          defaultProductCurrency: 'USD',
          defaultSaleInvoiceCurrency: 'LBP',
          defaultSalePaymentCurrency: 'USD',
        ),
      );

      final change = store.sync.changes.lastWhere(
        (item) => item.entityType == 'store_profile' && item.entityId == 'store',
      );
      expect((change.payload['branches'] as List).single['code'], 'S-02');
      expect(change.payload['legalName'], 'W14 Sync Legal');
      expect(change.payload['logoFileName'], 'sync-logo.png');
      expect(change.payload['logoDataBase64'], 'c3luYy1sb2dv');
      expect((change.payload['documentNumbering'] as Map)['invoicePrefix'],
          'SYNC-I-');
      expect(change.payload['baseCurrency'], 'USD');
      expect(change.payload['defaultSaleInvoiceCurrency'], 'LBP');
      expect(change.payload['defaultSalePaymentCurrency'], 'USD');
      final persistedEvent = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT operation, payload_json FROM sync_events
        WHERE entity_type = 'store_profile' AND entity_id = 'store'
        ORDER BY sequence DESC LIMIT 1
        ''',
      ).getSingle();
      expect(persistedEvent.read<String>('operation'), 'update');
      final persistedPayload = jsonDecode(
        persistedEvent.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect((persistedPayload['branches'] as List).single['code'], 'S-02');
      expect(persistedPayload['legalName'], 'W14 Sync Legal');
      expect(persistedPayload['logoFileName'], 'sync-logo.png');
      expect(persistedPayload['logoDataBase64'], 'c3luYy1sb2dv');
      expect(persistedPayload['defaultSaleInvoiceCurrency'], 'LBP');
    },
  );


  testWidgets(
    'AUD-T01C-M02-W3-SET-005-C-01 concurrent SettingsPage branding and general saves leave one complete durable profile',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-settings-race-manager',
          fullName: 'M02 W3 Settings Race Manager',
          username: 'm02-w3-settings-race-manager',
          passwordHash: '',
          roleId: 'm02-w3-settings-race-manager',
        ),
        currentRole: 'M02 W3 Settings Race Manager',
        permissions: <String>{AppPermission.settingsView, AppPermission.settingsManage},
        rememberLogin: false,
      );
      final initial = store.runtime.profile;
      const footerWinner = 'Concurrent branding footer witness';
      const storeNameWinner = 'Concurrent general profile witness';

      Widget settingsNavigator(String key) => Navigator(
            key: ValueKey<String>(key),
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => SettingsPage(
                store: store,
                onLocaleChanged: (_) {},
                onThemeModeChanged: (_) {},
                themeMode: ThemeMode.light,
              ),
            ),
          );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Row(
            children: <Widget>[
              Expanded(child: settingsNavigator('m02-settings-left')),
              const VerticalDivider(width: 1),
              Expanded(child: settingsNavigator('m02-settings-right')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage).first));
      final left = find.byKey(const ValueKey<String>('m02-settings-left'));
      final right = find.byKey(const ValueKey<String>('m02-settings-right'));
      final brandingCard = find.ancestor(
        of: find.descendant(
          of: left,
          matching: find.text(tr.text('organization_branding')),
        ),
        matching: find.byType(Card),
      );
      final generalCard = find.ancestor(
        of: find.descendant(
          of: right,
          matching: find.text(tr.text('organization_general')),
        ),
        matching: find.byType(Card),
      );
      final brandingEdit = find.descendant(
        of: brandingCard.first,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      final generalEdit = find.descendant(
        of: generalCard.first,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      await tester.ensureVisible(brandingEdit);
      await tester.tap(brandingEdit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(generalEdit);
      await tester.tap(generalEdit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final brandingDialog = find.ancestor(
        of: find.text(tr.text('organization_branding')),
        matching: find.byType(AlertDialog),
      );
      final generalDialog = find.ancestor(
        of: find.text(tr.text('organization_general')),
        matching: find.byType(AlertDialog),
      );
      await tester.enterText(
        find.descendant(of: brandingDialog.first, matching: find.byType(TextField)),
        footerWinner,
      );
      await tester.enterText(
        find.descendant(of: generalDialog.first, matching: find.byType(TextField)).first,
        storeNameWinner,
      );
      final brandingSave = find.descendant(
        of: brandingDialog.first,
        matching: find.widgetWithText(FilledButton, tr.text('save')),
      );
      final generalSave = find.descendant(
        of: generalDialog.first,
        matching: find.widgetWithText(FilledButton, tr.text('save')),
      );

      // Hold the real SQLite connection transaction open so neither profile
      // save can finish its durable write while the second SettingsPage action
      // is submitted. Both immediate cache postimages must be observed first.
      final database = SqliteMigrationManager.database!;
      final transactionEntered = Completer<void>();
      final releaseTransaction = Completer<void>();
      final heldTransaction = database.transaction(() async {
        transactionEntered.complete();
        await releaseTransaction.future;
      });
      await transactionEntered.future;
      try {
        await tester.tap(brandingSave);
        expect(store.runtime.profile.footerNote, footerWinner);
        expect(find.text(tr.text('store_profile_updated')), findsNothing);
        await tester.tap(generalSave);
        expect(store.runtime.profile.name, storeNameWinner);
        expect(store.runtime.profile.footerNote, initial.footerNote);
        expect(find.text(tr.text('store_profile_updated')), findsNothing);
      } finally {
        if (!releaseTransaction.isCompleted) releaseTransaction.complete();
        await heldTransaction;
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final profileRow = await database
          .customSelect(
            "SELECT value FROM settings WHERE key = 'store_profile_v5'",
          )
          .getSingle();
      final durable = StoreProfile.fromJson(
        jsonDecode(profileRow.read<String>('value')) as Map<String, dynamic>,
      );
      final brandingWon = durable.name == initial.name &&
          durable.footerNote == footerWinner;
      final generalWon = durable.name == storeNameWinner &&
          durable.footerNote == initial.footerNote;
      expect(brandingWon || generalWon, isTrue);
      expect(store.runtime.profile.name, durable.name);
      expect(store.runtime.profile.footerNote, durable.footerNote);
    },
  );



















}
