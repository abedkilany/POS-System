import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('concurrent consent grants converge to one persisted provider value',
      () async {
    final fixture = await M03Fixture.open();
    final preferences = await SharedPreferences.getInstance();
    await Future.wait(<Future<void>>[
      AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        granted: true,
      ),
      AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        granted: true,
      ),
    ]);
    await AssistantProviderSettingsService.setBusinessDataConsent(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      granted: true,
    );

    final consentKeys = preferences
        .getKeys()
        .where((key) => key.startsWith('ventio_assistant_consent_gemini_'))
        .toList();
    expect(consentKeys, hasLength(1));
    expect(
      preferences.getString(consentKeys.single),
      'gemini-business-data-v3',
    );
    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
      ),
      isTrue,
    );
  });
}
