import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Host cannot request transfer to become Host',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await tester.pumpWidget(
        m03App(SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: fixture.store,
        )),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')).last);
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(
          OutlinedButton,
          tr.text('request_to_become_host'),
        ),
        findsNothing,
      );
      expect(
        find.widgetWithText(
          FilledButton,
          tr.text('approve_host_transfer'),
        ),
        findsOneWidget,
      );
    },
  );
}
