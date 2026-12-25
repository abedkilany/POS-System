import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-077 expired Direct pairing code is cleared after fixture reopen',
    (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'm03-w2-pairing-expiry-restart-',
    );
    final databaseFile = File('${directory.path}/settings.sqlite');
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(() async {
      await fixture.close();
      directory.deleteSync(recursive: true);
    });
    await LocalDatabaseService.setString('direct_pairing_code_v1', 'M03-EXPIRED');
    await LocalDatabaseService.setString(
      'direct_pairing_expires_at_v1',
      DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String(),
    );
    await tester.runAsync(fixture.close);
    fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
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
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );

    expect(LocalDatabaseService.getString('direct_pairing_code_v1'), isNull);
    expect(LocalDatabaseService.getString('direct_pairing_expires_at_v1'), isNull);
    expect(find.text('M03-EXPIRED'), findsNothing);
    final persisted = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM settings WHERE key IN (?, ?)',
      variables: const <Variable<Object>>[
        Variable.withString('direct_pairing_code_v1'),
        Variable.withString('direct_pairing_expires_at_v1'),
      ],
    ).getSingle();
    expect(persisted.read<int>('count'), 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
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
    expect(LocalDatabaseService.getString('direct_pairing_code_v1'), isNull);
    expect(LocalDatabaseService.getString('direct_pairing_expires_at_v1'), isNull);
  });

  testWidgets('AUX-077 active Direct pairing code survives Sync settings mount',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await LocalDatabaseService.setString('direct_pairing_code_v1', 'M03-ACTIVE');
    await LocalDatabaseService.setString(
      'direct_pairing_expires_at_v1',
      DateTime.now().add(const Duration(minutes: 2)).toIso8601String(),
    );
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
    expect(find.text('Regenerate Direct Code'), findsOneWidget);
    expect(LocalDatabaseService.getString('direct_pairing_code_v1'),
        'M03-ACTIVE');
    await tester.tap(find.text(tr.text('show_code')));
    await tester.pumpAndSettle();
    expect(find.text('M03-ACTIVE'), findsOneWidget);
  });
}
