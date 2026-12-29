import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _syncState(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final state = <String, Object?>{};
  for (final key in <String>[
    'app_identity_v1',
    'sync_changes_v1',
    'sync_queue_v1',
  ]) {
    final rows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
    ).get();
    state['setting:$key'] =
        rows.isEmpty ? null : rows.single.read<String>('value');
  }
  for (final table in <String>[
    'sync_events',
    'pending_sync_changes',
    'sync_queue',
  ]) {
    final rows = await fixture.database
        .customSelect('SELECT * FROM $table ORDER BY id')
        .get();
    state[table] = rows.map((row) => row.data).toList(growable: false);
  }
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-10 SYS-023 Settings clear removes invalid identity queue locally',
    (tester) async {
      final openedFixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      );
      final fixture = openedFixture!;
      addTearDown(fixture.close);
      await tester.runAsync(() async {
        await LanSyncSettings(
          host: '127.0.0.1',
          port: 8787,
          autoSyncEnabled: false,
          hostModeEnabled: false,
          setupComplete: true,
          mode: LanSyncDeviceMode.client,
          secret: 'R17-W3-SYS023-secret',
        ).save();
        await fixture.store.runtime.updateDeviceName(
          'R17 SYS-023 pending identity',
        );
      });
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      final identityBytesBefore =
          LocalDatabaseService.getString('app_identity_v1');
      final stateBefore = await tester.runAsync(() => _syncState(fixture));
      expect(stateBefore!['pending_sync_changes'], hasLength(1));
      expect(stateBefore['sync_queue'], hasLength(1));
      final identityEventsBefore = (stateBefore['sync_events'] as List<dynamic>)
          .where((row) => row['entity_type'] == 'app_identity')
          .toList(growable: false);
      expect(identityEventsBefore, hasLength(1));

      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en')],
        home: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear invalid pending'));
      await tester.pumpAndSettle();
      expect(find.text('Clear sync settings pending changes?'), findsOneWidget);
      await tester.tap(find.text('Clear').last);
      await tester.pumpAndSettle();

      expect(fixture.store.sync.pendingChanges, isEmpty);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      expect(LocalDatabaseService.getString('app_identity_v1'), identityBytesBefore);
      final stateAfter = await tester.runAsync(() => _syncState(fixture));
      expect(stateAfter!['setting:app_identity_v1'], identityBytesBefore);
      expect(stateAfter['pending_sync_changes'], isEmpty);
      expect(stateAfter['sync_queue'], isEmpty);
      final identityEventsAfter = (stateAfter['sync_events'] as List<dynamic>)
          .where((row) => row['entity_type'] == 'app_identity')
          .toList(growable: false);
      expect(identityEventsAfter, isEmpty);
      expect(stateAfter['setting:sync_changes_v1'], '[]');
      expect(stateAfter['setting:sync_queue_v1'], '[]');
      expect(fixture.store.runtime.identity.deviceName,
          'R17 SYS-023 pending identity');
      expect(jsonDecode(identityBytesBefore!)['deviceName'],
          'R17 SYS-023 pending identity');
    },
  );
}
