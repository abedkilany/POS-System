import 'dart:convert';
import 'dart:io';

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
    final rows = await fixture.database
        .customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: <Variable<Object>>[Variable<String>(key)],
        )
        .get();
    state['setting:$key'] = rows.isEmpty
        ? null
        : rows.single.read<String>('value');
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
    'R18 SYS-023 mounted queue cleanup preserves active business work without contacting the LAN peer',
    (tester) async {
      m03UseWideView(tester);
      final requests = <String>[];
      final peer = (await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      peer.listen((request) async {
        requests.add(request.uri.path);
        request.response.statusCode = HttpStatus.serviceUnavailable;
        await request.response.close();
      });
      addTearDown(() => peer.close(force: true));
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
          port: peer.port,
          autoSyncEnabled: false,
          hostModeEnabled: false,
          setupComplete: true,
          mode: LanSyncDeviceMode.client,
          secret: 'R17-W3-SYS023-secret',
        ).save();
        await fixture.store.runtime.updateStoreProfile(
          fixture.store.runtime.profile.copyWith(
            legalName: 'SYS-023 retained work',
          ),
        );
        await fixture.store.runtime.updateDeviceName(
          'R17 SYS-023 pending identity',
        );
      });
      expect(
        fixture.store.sync.pendingChanges.where(
          (change) => change.entityType == 'app_identity',
        ),
        hasLength(1),
      );
      final identityBytesBefore = LocalDatabaseService.getString(
        'app_identity_v1',
      );
      final stateBefore = await tester.runAsync(() => _syncState(fixture));
      final pendingBefore = (stateBefore!['pending_sync_changes'] as List)
          .cast<Map<String, Object?>>();
      final invalid = pendingBefore.singleWhere(
        (row) => row['entity_type'] == 'app_identity',
      );
      final retained = pendingBefore
          .where((row) => row['entity_type'] != 'app_identity')
          .toList();
      expect(
        retained.where((row) => row['entity_type'] == 'store_profile'),
        hasLength(1),
      );
      final queueBefore = (stateBefore['sync_queue'] as List)
          .cast<Map<String, Object?>>();
      expect(
        queueBefore.where((row) => row['change_id'] == invalid['id']),
        isNotEmpty,
      );
      expect(requests, isEmpty);
      final identityEventsBefore = (stateBefore['sync_events'] as List<dynamic>)
          .where((row) => row['entity_type'] == 'app_identity')
          .toList(growable: false);
      expect(identityEventsBefore, hasLength(1));

      await tester.pumpWidget(
        MaterialApp(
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
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear invalid pending'));
      await tester.pumpAndSettle();
      expect(find.text('Clear sync settings pending changes?'), findsOneWidget);
      await tester.tap(find.text('Clear').last);
      await tester.pumpAndSettle();

      expect(
        fixture.store.sync.pendingChanges.where(
          (change) => change.entityType == 'app_identity',
        ),
        isEmpty,
      );
      expect(fixture.store.runtime.profile.legalName, 'SYS-023 retained work');
      expect(requests, isEmpty);
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        identityBytesBefore,
      );
      final stateAfter = await tester.runAsync(() => _syncState(fixture));
      expect(stateAfter!['setting:app_identity_v1'], identityBytesBefore);
      expect(stateAfter['pending_sync_changes'], retained);
      expect(
        stateAfter['sync_queue'],
        queueBefore.where((row) => row['change_id'] != invalid['id']).toList(),
      );
      final identityEventsAfter = (stateAfter['sync_events'] as List<dynamic>)
          .where((row) => row['entity_type'] == 'app_identity')
          .toList(growable: false);
      expect(identityEventsAfter, isEmpty);
      expect(
        (stateAfter['sync_events'] as List).cast<Map<String, Object?>>(),
        (stateBefore['sync_events'] as List)
            .cast<Map<String, Object?>>()
            .where((row) => row['entity_type'] != 'app_identity')
            .toList(),
      );
      expect(requests, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        fixture.store.runtime.identity.deviceName,
        'R17 SYS-023 pending identity',
      );
      expect(
        jsonDecode(identityBytesBefore!)['deviceName'],
        'R17 SYS-023 pending identity',
      );
    },
  );
}
