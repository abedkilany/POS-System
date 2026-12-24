import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant settings remove the selected provider key',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.gemini;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-fixture-provider-key',
      );
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isTrue,
      );

      await tester.pumpWidget(
        m03App(AssistantProviderSettingsPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantProviderSettingsPage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('assistant_remove_key'),
      ));
      await tester.pumpAndSettle();

      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, tr.text('assistant_remove_key')),
          findsNothing);
    },
  );
}
