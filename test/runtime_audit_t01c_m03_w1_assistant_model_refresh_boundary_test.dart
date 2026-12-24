import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('model refresh reports the missing API key boundary',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    await tester.pumpWidget(
      m03App(AssistantProviderSettingsPage(store: fixture.store)),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantProviderSettingsPage)),
    );
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('assistant_models_refresh')),
    );
    await tester.pumpAndSettle();

    expect(find.text(tr.text('assistant_missing_api_key')), findsOneWidget);
    expect(find.text(tr.text('assistant_models_loaded')), findsNothing);
  });
}
