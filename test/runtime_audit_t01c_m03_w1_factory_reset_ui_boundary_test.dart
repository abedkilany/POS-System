import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('factory reset UI rejects invalid token and confirmation input',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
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
    await tester.tap(find.text(tr.text('settings_backups')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('reset_all_data')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('continue')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, M03Fixture.ownerPassword);
    await tester.tap(find.text(tr.text('continue')));
    await tester.pumpAndSettle();

    final token = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    final textFields = find.byType(TextField);
    await tester.enterText(textFields.at(0), 'wrong-$token');
    await tester.enterText(textFields.at(1), M03Fixture.ownerPassword);
    await tester.enterText(textFields.at(2), 'CONFIRM');
    await tester.pumpAndSettle();
    var verify = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('verify')),
    );
    expect(verify.onPressed, isNull);
    expect(fixture.store.runtime.identity.storeId, 'ST-M03AUDIT');

    await tester.enterText(textFields.at(0), token);
    await tester.enterText(textFields.at(2), 'CONFIRM-');
    await tester.pumpAndSettle();
    verify = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('verify')),
    );
    expect(verify.onPressed, isNull);

    await tester.enterText(textFields.at(2), 'CONFIRM');
    await tester.tap(find.widgetWithText(FilledButton, tr.text('verify')));
    await tester.pumpAndSettle();
    final finalConfirmationField = find.byType(TextField).first;
    await tester.enterText(finalConfirmationField, 'CONFIRM-');
    await tester.pumpAndSettle();
    final erase = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('erase_everything')),
    );
    expect(erase.onPressed, isNull);
    expect(fixture.store.runtime.identity.storeId, 'ST-M03AUDIT');
  });
}
