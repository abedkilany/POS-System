import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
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

  testWidgets(
    'M03 assistant settings remove key from platform storage',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-physical-storage-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      expect(secureStorage.values, contains(key));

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

      expect(secureStorage.values, isNot(contains(key)));
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: fixture.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(find.text(tr.text('assistant_key_removed')), findsOneWidget);
    },
  );

  testWidgets(
    'M03 removed assistant key remains absent after a fresh store restart',
    (tester) async {
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      const provider = AssistantProvider.gemini;
      const key = 'M03-restart-provider-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: key,
      );
      expect(secureStorage.values, contains(key));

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
      expect(secureStorage.values, isNot(contains(key)));

      await fixture.store.runtime.prepareForShutdown();
      await LocalDatabaseService.resetForTesting();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(secureStorageValues: secureStorage),
      ))!;
      expect(
        await AssistantProviderSettingsService.hasApiKey(
          store: reopened.store,
          provider: provider,
        ),
        isFalse,
      );
      expect(secureStorage.values, isNot(contains(key)));
    },
  );
}
