import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<String> _waitForNewExpiry(
  WidgetTester tester, {
  String? differentFrom,
}) async {
  final value = await tester.runAsync(() async {
    final timer = Stopwatch()..start();
    while (timer.elapsed < const Duration(seconds: 5)) {
      final current =
          LocalDatabaseService.getString('lan_pairing_expires_at_v1');
      if (current != null && current != differentFrom) return current;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw StateError('No current LAN pairing expiry was persisted.');
  });
  await tester.pump();
  return value!;
}

void main() {
  testWidgets('M03 LAN pairing-code regeneration keeps one persisted active code',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    final portReservation = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final port = portReservation.port;
    await portReservation.close();
    final lan = LanSyncSettings(
      host: '127.0.0.1',
      port: port,
      autoSyncEnabled: false,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
    );
    await lan.save();
    final service = LanSyncService(fixture.store);
    addTearDown(service.stopHost);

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
    await tester.tap(find.text(tr.text('generate_lan_code')));
    await tester.pump();

    final firstExpiry = await _waitForNewExpiry(tester);
    final first = LanSyncSettings.load();
    expect(first.secret, isNotEmpty);
    await tester.tap(find.text(tr.text('regenerate_new_lan_code')));
    await tester.pump();

    final regeneratedExpiry = await _waitForNewExpiry(
      tester,
      differentFrom: firstExpiry,
    );
    final regenerated = LanSyncSettings.load();
    expect(regenerated.secret, isNotEmpty);
    expect(regenerated.secret, isNot(first.secret));
    expect(
      DateTime.parse(regeneratedExpiry!).isAtSameMomentAs(
        regenerated.pairingCodeExpiresAt!,
      ),
      isTrue,
    );
    expect(regenerated.pairingCodeExpiresAt, isNotNull);
    expect(regenerated.pairingCodeExpiresAt!.isAfter(DateTime.now()), isTrue);
    expect(regenerated.host, lan.host);
    expect(regenerated.port, port);
    final rawSettings = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(LanSyncSettings.storageKey),
      ],
    ).get();
    expect(rawSettings, hasLength(1));
    final persistedSettings =
        jsonDecode(rawSettings.single.read<String>('value')) as Map<String, dynamic>;
    expect(persistedSettings['secret'], regenerated.secret);
    final expiryRowCount = await fixture.database.customSelect(
      "SELECT COUNT(*) AS row_count FROM settings WHERE key = 'lan_pairing_expires_at_v1'",
    ).getSingle();
    expect(expiryRowCount.read<int>('row_count'), 1);
  });
}
