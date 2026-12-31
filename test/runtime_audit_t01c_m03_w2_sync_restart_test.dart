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

  testWidgets('M03 successful Sync now state survives SQLite reopen',
      (tester) async {
    final directory = Directory.systemTemp.createTempSync('m03-sync-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/client.sqlite');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    addTearDown(() => fixture.close());
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final pullFinished = Completer<void>();
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'changes': <Object>[]}));
      await request.response.close();
      if (!pullFinished.isCompleted) pullFinished.complete();
    });
    final cursor = DateTime.utc(2026, 8, 5, 12);
    await LanSyncSettings(
      host: '127.0.0.1',
      port: server.port,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-w2-sync-restart-token',
      lastPullCursor: cursor,
    ).save();
    m03UseWideView(tester);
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
    await tester.tap(find.widgetWithText(FilledButton, tr.text('sync_now')));
    await tester.runAsync(
      () => pullFinished.future.timeout(const Duration(seconds: 5)),
    );
    await tester.pumpAndSettle();
    expect(paths, <String>['/changes/pull']);
    expect(find.textContaining(tr.text('sync_completed')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await fixture.close();
    fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      ),
    ))!;
    final persisted = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('host_authoritative_sync_device_state_v1'),
      ],
    ).getSingle();
    final deviceState = jsonDecode(persisted.read<String>('value'))
        as Map<String, dynamic>;
    expect(deviceState['lastSyncTransport'], 'lan');
    expect(DateTime.tryParse(deviceState['lastSeenAt'].toString()), isNotNull);
  });
}
