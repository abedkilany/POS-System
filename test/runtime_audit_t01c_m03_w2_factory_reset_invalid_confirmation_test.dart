import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
      'M03 local factory reset rejects an incorrect confirmation word',
      (tester) async {
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(role: DeviceRole.client),
    ))!;
    const key = 'm03_w2_reset_guard_fixture_v1';
    const value = '{"sentinel":"preserve-before-reset"}';
    await LocalDatabaseService.setString(key, value);
    final deviceIdBefore = fixture.store.runtime.identity.deviceId;
    final activeUserBefore = fixture.store.security.activeUser?.id;

    const contextKey = Key('m03-w2-reset-confirmation-context');
    await tester.pumpWidget(m03App(
      Builder(
        key: contextKey,
        builder: (_) => const Scaffold(body: SizedBox.shrink()),
      ),
    ));
    final context = tester.element(find.byKey(contextKey));
    final resetFlow =
        SettingsBackupActions.clearLocalData(context, fixture.store);
    await tester.pumpAndSettle();

    final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog)));
    final confirmation = find.byWidgetPredicate(
      (widget) => widget is TextField &&
          widget.decoration?.labelText == tr.text('confirmation_word'),
    );
    final clearAction =
        find.widgetWithText(FilledButton, tr.text('clear_this_device'));
    expect(tester.widget<FilledButton>(clearAction).onPressed, isNull);
    await tester.enterText(confirmation, 'CONFIRMX');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(clearAction).onPressed, isNull);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
    await tester.pumpAndSettle();
    await resetFlow;

    expect(fixture.store.runtime.identity.deviceId, deviceIdBefore);
    expect(fixture.store.security.activeUser?.id, activeUserBefore);
    final stored = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString(key),
      ],
    ).getSingle();
    expect(stored.read<String>('value'), value);
    final resetAudit = await fixture.database.customSelect(
      "SELECT id FROM audit_logs WHERE action = 'factory_reset_started' "
      'AND entity_id = ?',
      variables: <Variable<Object>>[
        Variable.withString(fixture.store.runtime.identity.storeId),
      ],
    ).get();
    expect(resetAudit, isEmpty);
    expect(jsonDecode(stored.read<String>('value')), {
      'sentinel': 'preserve-before-reset',
    });
  });
}
