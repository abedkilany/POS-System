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

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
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
    'AUD-T01C-M02-W3-SET-008-FA-02 failed document numbering dialog save preserves profile preimage',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-set008-numbering-manager',
          fullName: 'W3 SET008 Numbering Manager',
          username: 'w3-set008-numbering-manager',
          passwordHash: '',
          roleId: 'w3-set008-numbering-manager-role',
          extraPermissions: <String>{AppPermission.settingsManage},
        ),
        currentRole: 'w3-set008-numbering-manager-role',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      final before = store.runtime.profile;
      final db = SqliteMigrationManager.database!;
      final persistedBefore = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final serializedBefore = persistedBefore.read<String>('value');
      Future<int> profileSyncCount(String table) async {
        final row = await db.customSelect(
          "SELECT COUNT(*) AS n FROM $table "
          "WHERE entity_type = 'store_profile'",
        ).getSingle();
        return row.read<int>('n');
      }

      final pendingBefore = await profileSyncCount('pending_sync_changes');
      final eventsBefore = await profileSyncCount('sync_events');
      final queueBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_queue q "
        'JOIN sync_events e ON e.id = q.change_id '
        "WHERE e.entity_type = 'store_profile'",
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_numbering_profile_save
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 numbering profile failure');
        END
      ''');

      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final tr = AppLocalizations.of(page);
      final documentCard = find.ancestor(
        of: find.text(tr.text('document_settings')),
        matching: find.byType(Card),
      ).first;
      final edit = find.descendant(
        of: documentCard,
        matching: find.widgetWithText(FilledButton, tr.text('edit')),
      );
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      await tester.enterText(find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      ).first, 'W3-ROLLBACK-');
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, tr.text('save')),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNotNull);
      expect(
        store.runtime.profile.documentNumbering.invoicePrefix,
        before.documentNumbering.invoicePrefix,
      );
      expect(store.sync.changes.where(
        (change) => change.entityType == 'store_profile',
      ), isEmpty);
      final persistedAfter = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(persistedAfter.read<String>('value'), serializedBefore);
      final decodedAfter = jsonDecode(persistedAfter.read<String>('value')) as Map;
      final docs = decodedAfter['documentNumbering'] as Map;
      expect(docs['invoicePrefix'], before.documentNumbering.invoicePrefix);
      expect(await profileSyncCount('pending_sync_changes'), pendingBefore);
      expect(await profileSyncCount('sync_events'), eventsBefore);
      final queueAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_queue q "
        'JOIN sync_events e ON e.id = q.change_id '
        "WHERE e.entity_type = 'store_profile'",
      ).getSingle();
      expect(queueAfter.read<int>('n'), queueBefore.read<int>('n'));
      await db.customStatement(
        'DROP TRIGGER IF EXISTS w3_abort_numbering_profile_save',
      );
    },
  );
}
