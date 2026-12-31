import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';
import 'package:ventio/models/sync_queue_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 retrying Sync now does not resend an acknowledged change',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    m03UseWideView(tester);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const changeId = 'm03-w2-sync-retry-change';
    final pushedIds = <String>[];
    final firstSyncFinished = Completer<void>();
    final secondSyncFinished = Completer<void>();
    var pullCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/changes/push') {
        final payload = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        final changes = payload['changes'] as List<dynamic>;
        pushedIds.addAll(changes.map((change) => (change as Map)['id'].toString()));
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({'ackIds': [changeId]}));
        await request.response.close();
        return;
      }
      if (request.uri.path == '/changes/pull') {
        pullCount += 1;
        request.response.statusCode = HttpStatus.ok;
        request.response.write('{"changes":[]}');
        await request.response.close();
        final done = pullCount == 1 ? firstSyncFinished : secondSyncFinished;
        if (!done.isCompleted) done.complete();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.write('healthy');
      await request.response.close();
    });
    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-w2-sync-retry-token',
    ).save();

    final now = DateTime.utc(2026, 8, 5, 12);
    final identity = fixture.store.runtime.identity;
    final draft = SyncChange(
      id: changeId,
      entityType: 'product',
      entityId: 'm03-w2-sync-retry-product',
      operation: 'create',
      deviceId: identity.deviceId,
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeEpoch: identity.storeEpoch,
      createdAt: now,
      payload: <String, dynamic>{
        'id': 'm03-w2-sync-retry-product',
        'name': 'M03 retry fixture product',
        'code': 'M03-RETRY-1',
        'createdAt': now.toIso8601String(),
        'updatedAt': now.toIso8601String(),
      },
    );
    await fixture.store.sync.applyRemoteChanges(<SyncChange>[draft]);
    await LocalDatabaseService.replaceBusinessEntityJsonListImmediate(
      'sync_queue_v1',
      <Map<String, dynamic>>[
        SyncQueueItem(
          id: '$changeId-host',
          changeId: changeId,
          target: 'host',
          status: 'pending',
          attempts: 0,
          createdAt: now,
          updatedAt: now,
        ).toJson(),
      ],
    );
    await fixture.store.runtime.refreshAfterDatabaseChange('sync_queue_v1');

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
    final syncNow = find.widgetWithText(FilledButton, tr.text('sync_now'));
    expect(syncNow, findsOneWidget);

    await tester.tap(syncNow);
    await tester.runAsync(
      () => firstSyncFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
    expect(fixture.store.sync.queue.single.changeId, changeId);
    expect(fixture.store.sync.queue.single.status, 'synced');

    await tester.tap(syncNow);
    await tester.runAsync(
      () => secondSyncFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(pushedIds, [changeId]);
    expect(pullCount, 2);
    expect(fixture.store.sync.queue, hasLength(1));
    expect(fixture.store.sync.queue.single.status, 'synced');
  });
}
