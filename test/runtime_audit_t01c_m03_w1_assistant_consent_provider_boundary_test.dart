import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('assistant consent grant and revoke stay within the selected provider',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await AssistantProviderSettingsService.setBusinessDataConsent(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      granted: true,
    );
    await AssistantProviderSettingsService.setBusinessDataConsent(
      store: fixture.store,
      provider: AssistantProvider.openAi,
      granted: true,
    );

    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
      ),
      isTrue,
    );
    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.openAi,
      ),
      isTrue,
    );
    await AssistantProviderSettingsService.setBusinessDataConsent(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      granted: false,
    );

    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
      ),
      isFalse,
    );
    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.openAi,
      ),
      isTrue,
    );
  });
}
