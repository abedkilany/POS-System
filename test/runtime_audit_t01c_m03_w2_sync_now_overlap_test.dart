import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 Sync now serializes overlapping LAN pulls', (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    m03UseWideView(tester);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final pullSeen = Completer<void>();
    final releasePull = Completer<void>();
    final pullFinished = Completer<void>();
    var pullCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/changes/pull') {
        pullCount += 1;
        if (!pullSeen.isCompleted) pullSeen.complete();
        await releasePull.future;
        request.response.statusCode = HttpStatus.ok;
        request.response.write('{"changes":[]}');
        await request.response.close();
        if (!pullFinished.isCompleted) pullFinished.complete();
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
      secret: 'm03-w2-sync-now-token',
    ).save();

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
    final syncAction = tester.widget<FilledButton>(syncNow).onPressed!;

    syncAction();
    await tester.runAsync(
      () => pullSeen.future.timeout(const Duration(seconds: 5)),
    );
    syncAction();
    expect(pullCount, 1);
    releasePull.complete();
    await tester.runAsync(
      () => pullFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();

    expect(pullCount, 1);
    expect(find.textContaining(tr.text('sync_completed')), findsOneWidget);
    final persistedRows = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('host_authoritative_sync_device_state_v1'),
      ],
    ).get();
    expect(persistedRows, hasLength(1));
    final persistedState =
        jsonDecode(persistedRows.single.read<String>('value')) as Map<String, dynamic>;
    expect(persistedState['lastSyncTransport'], 'lan');
    expect(DateTime.tryParse(persistedState['lastSeenAt'].toString()), isNotNull);
  });
}
