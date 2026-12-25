import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _waitForPairingExpiry(WidgetTester tester) async {
  await tester.runAsync(() async {
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 5)) {
      if (LocalDatabaseService.getString('lan_pairing_expires_at_v1') != null) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw StateError('No LAN pairing expiry was persisted.');
  });
  await tester.pump();
}

void main() {
  testWidgets('M03 concurrent LAN pairing requests persist one active expiry',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    final reservation = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = reservation.port;
    await reservation.close();
    await LanSyncSettings(
      host: '127.0.0.1',
      port: port,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
    ).save();
    final service = LanSyncService(fixture.store);
    addTearDown(service.stopHost);
    await fixture.database.customStatement('''
      CREATE TABLE m03_pairing_expiry_write_count (
        id INTEGER PRIMARY KEY,
        value INTEGER NOT NULL
      )
    ''');
    await fixture.database.customStatement(
      'INSERT INTO m03_pairing_expiry_write_count (id, value) VALUES (1, 0)',
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_count_lan_pairing_expiry
      AFTER INSERT ON settings
      WHEN NEW.key = 'lan_pairing_expires_at_v1'
      BEGIN
        UPDATE m03_pairing_expiry_write_count SET value = value + 1 WHERE id = 1;
      END
    ''');
    addTearDown(() async {
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS m03_count_lan_pairing_expiry',
      );
      await fixture.database.customStatement(
        'DROP TABLE IF EXISTS m03_pairing_expiry_write_count',
      );
    });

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
    final generate = tester
        .widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, tr.text('generate_lan_code')),
        )
        .onPressed!;

    // Invoke the same UI callback twice before yielding to the async Host
    // startup. The widget's busy guard should admit only the first request.
    generate();
    generate();
    await tester.pump();
    await _waitForPairingExpiry(tester);

    final counter = await fixture.database.customSelect(
      'SELECT value FROM m03_pairing_expiry_write_count WHERE id = 1',
    ).getSingle();
    expect(counter.read<int>('value'), 1);
    expect(LanSyncSettings.load().secret, isNotEmpty);
  });
}
