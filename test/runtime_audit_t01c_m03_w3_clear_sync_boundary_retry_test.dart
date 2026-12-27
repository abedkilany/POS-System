import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _syncStateRows(M03Fixture fixture) async {
  final rows = await fixture.database.customSelect(
    'SELECT key, value FROM local_key_values '
    'WHERE key IN (?, ?, ?) ORDER BY key',
    variables: <Variable<Object>>[
      Variable<String>(SyncSqliteStore.syncChangesKey),
      Variable<String>(SyncSqliteStore.syncQueueKey),
      Variable<String>(SyncSqliteStore.syncSequenceKey),
    ],
  ).get();
  return <String, Object?>{
    for (final row in rows) row.read<String>('key'): row.read<String>('value'),
  };
}

Future<M03Fixture> _pendingIdentityFixture({File? file}) async {
  final fixture = await M03Fixture.open(
    file: file,
    role: DeviceRole.client,
    syncMode: SyncMode.lanOnly,
  );
  await LanSyncSettings(
    host: '127.0.0.1',
    port: 8787,
    autoSyncEnabled: false,
    hostModeEnabled: false,
    setupComplete: true,
    mode: LanSyncDeviceMode.client,
    secret: 'M03-local-paired-client-secret',
  ).save();
  await fixture.store.sync.updateAppIdentityLocalOnly(
    fixture.store.runtime.identity.copyWith(activeSyncTransport: 'lan'),
  );
  await fixture.store.runtime.updateDeviceName('M03 pending identity update');
  return fixture;
}

void main() {
  testWidgets(
    'M03 sync-view-only actor cannot start the Settings clear-pending action',
    (tester) async {
      m03UseWideView(tester);
      final fixture = (await tester.runAsync(_pendingIdentityFixture))!;
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w3-clear-sync-viewer',
          fullName: 'M03 clear sync viewer',
          username: 'm03-w3-clear-sync-viewer',
          passwordHash: '',
          roleId: 'm03-w3-clear-sync-viewer',
        ),
        currentRole: 'm03-w3-clear-sync-viewer',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
        },
        rememberLogin: false,
      );
      final before = await _syncStateRows(fixture);
      expect(fixture.store.sync.pendingChanges, hasLength(1));

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      final clearAction =
          find.widgetWithText(OutlinedButton, tr.text('clear_invalid_pending'));
      expect(clearAction, findsOneWidget);
      expect(tester.widget<OutlinedButton>(clearAction).onPressed, isNull);
      await tester.tap(clearAction, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('clear_sync_settings_pending')), findsNothing);
      expect(await _syncStateRows(fixture), before);
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.security.hasPermission(AppPermission.syncManage),
          isFalse);
    },
  );

  testWidgets(
    'M03 Settings clear action is a no-op when no pending changes exist',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      expect(fixture.store.sync.pendingCount, 0);
      final before = await _syncStateRows(fixture);

      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      final clearAction =
          find.widgetWithText(OutlinedButton, tr.text('clear_invalid_pending'));
      expect(clearAction, findsOneWidget);
      await tester.tap(clearAction);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('clear_sync_settings_pending')), findsNothing);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      expect(await _syncStateRows(fixture), before);
    },
  );

  testWidgets(
    'M03 Settings clear action updates persisted sync changes and queue',
    (tester) async {
      m03UseWideView(tester);
      final fixture =
          (await tester.runAsync(_pendingIdentityFixture))!;
      addTearDown(fixture.close);
      final identityBefore = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      await tester.pumpWidget(
        m03App(SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();

      final clearAction =
          find.widgetWithText(OutlinedButton, tr.text('clear_invalid_pending'));
      expect(clearAction, findsOneWidget);
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      await tester.tap(clearAction);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('clear_sync_settings_pending')), findsOneWidget);
      await tester.tap(find.text(tr.text('clear')).last);
      await tester.pumpAndSettle();

      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      expect(find.text(tr.text('sync_settings_pending_cleared').replaceAll(
        '{count}',
        '1',
      )), findsOneWidget);
      final durable = await _syncStateRows(fixture);
      expect(
        jsonDecode(durable[SyncSqliteStore.syncChangesKey]! as String),
        isEmpty,
      );
      expect(
        jsonDecode(durable[SyncSqliteStore.syncQueueKey]! as String),
        isEmpty,
      );
      final identityAfter = await fixture.database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      expect(
        identityAfter.read<String>('value'),
        identityBefore.read<String>('value'),
      );
      final remainingEvents = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_events '
        "WHERE entity_type = 'app_identity'",
      ).getSingle();
      expect(remainingEvents.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 clearing with no eligible pending identity updates is a no-op',
    () async {
      final fixture = await M03Fixture.open();
      final beforeRows = await _syncStateRows(fixture);
      final beforeChanges = fixture.store.sync.pendingChanges;
      final beforeQueue = fixture.store.sync.pendingQueue;
      final beforeCount = fixture.store.sync.pendingCount;

      final removed =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

      expect(removed, 0);
      expect(await _syncStateRows(fixture), beforeRows);
      expect(fixture.store.sync.pendingChanges, beforeChanges);
      expect(fixture.store.sync.pendingQueue, beforeQueue);
      expect(fixture.store.sync.pendingCount, beforeCount);
    },
  );

  test(
    'M03 replaying a completed pending-change clear leaves its durable state stable',
    () async {
      final fixture = await _pendingIdentityFixture();
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));

      final firstRemoved =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();
      final afterFirstClear = await _syncStateRows(fixture);
      final secondRemoved =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();

      expect(firstRemoved, 1);
      expect(secondRemoved, 0);
      expect(await _syncStateRows(fixture), afterFirstClear);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final persistedChanges =
          jsonDecode(afterFirstClear[SyncSqliteStore.syncChangesKey]! as String)
              as List<dynamic>;
      final persistedQueue =
          jsonDecode(afterFirstClear[SyncSqliteStore.syncQueueKey]! as String)
              as List<dynamic>;
      expect(persistedChanges, isEmpty);
      expect(persistedQueue, isEmpty);
    },
  );

  test(
    'M03 overlapping pending-change clears remove one eligible change once',
    () async {
      final fixture = await _pendingIdentityFixture();
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));

      final results = await Future.wait([
        fixture.store.sync.clearLocalOnlyPendingSyncChanges(),
        fixture.store.sync.clearLocalOnlyPendingSyncChanges(),
      ]);

      expect(results, contains(1));
      expect(results, contains(0));
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final persisted = await _syncStateRows(fixture);
      expect(
        jsonDecode(persisted[SyncSqliteStore.syncChangesKey]! as String),
        isEmpty,
      );
      expect(
        jsonDecode(persisted[SyncSqliteStore.syncQueueKey]! as String),
        isEmpty,
      );
    },
  );

  test(
    'M03 failed change persistence exposes the separate queue clear boundary',
    () async {
      final fixture = await _pendingIdentityFixture();
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_pending_change_clear
        BEFORE DELETE ON pending_sync_changes
        WHEN OLD.event_id = '$changeId'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected pending-change delete failure');
        END;
      ''');

      await expectLater(
        fixture.store.sync.clearLocalOnlyPendingSyncChanges(),
        throwsA(anything),
      );

      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final durableChanges = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes '
        'WHERE event_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final durableQueue = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(durableChanges.read<int>('row_count'), 1);
      expect(durableQueue.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 cleared pending identity change does not return after SQLite reopen',
    () async {
      final root = Directory.systemTemp.createTempSync('m03-clear-sync-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      var fixture = await _pendingIdentityFixture(file: databaseFile);
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      final changeId = fixture.store.sync.pendingChanges.single.id;

      final removed =
          await fixture.store.sync.clearLocalOnlyPendingSyncChanges();
      expect(removed, 1);
      expect(fixture.store.sync.pendingChanges, isEmpty);
      await fixture.close();

      fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      final eventRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'app_identity'",
      ).getSingle();
      final pendingRows = await fixture.database.customSelect(
        "SELECT COUNT(*) AS row_count FROM pending_sync_changes "
        "WHERE entity_type = 'app_identity'",
      ).getSingle();
      final queueRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(eventRows.read<int>('row_count'), 0);
      expect(pendingRows.read<int>('row_count'), 0);
      expect(queueRows.read<int>('row_count'), 0);
    },
  );
}
