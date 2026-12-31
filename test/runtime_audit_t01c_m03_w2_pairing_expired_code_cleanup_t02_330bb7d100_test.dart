// T02 targeted integration: 9380e95e4a1e4a37f3427d3a3c472a4e7010e641
// Original witness: test/runtime_audit_t01c_m03_w2_pairing_expired_code_cleanup_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('AUX-077 expired Direct pairing code is cleared on Sync settings mount',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await LocalDatabaseService.setString('direct_pairing_code_v1', 'M03-EXPIRED');
    await LocalDatabaseService.setString(
      'direct_pairing_expires_at_v1',
      DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String(),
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
  });
}
