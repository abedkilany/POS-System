import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stale assistant data-sharing consent revision is not accepted',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-stale-consent-user',
        fullName: 'M03 stale consent user',
        username: 'm03-stale-consent-user',
        passwordHash: '',
        roleId: 'm03-w1-stale-consent-user',
      ),
      currentRole: 'm03-w1-stale-consent-user',
      permissions: const <String>{},
      rememberLogin: false,
    );
    const provider = AssistantProvider.gemini;
    final scope = sha256
        .convert(utf8.encode(
          '${fixture.store.runtime.identity.storeId}\u001f'
          '${fixture.store.security.activeUser!.id}',
        ))
        .toString();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'ventio_assistant_consent_${provider.storageId}_$scope',
      'gemini-business-data-v2',
    );

    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: provider,
      ),
      isFalse,
    );
    await AssistantProviderSettingsService.setBusinessDataConsent(
      store: fixture.store,
      provider: provider,
      granted: true,
    );
    expect(
      await AssistantProviderSettingsService.hasBusinessDataConsent(
        store: fixture.store,
        provider: provider,
      ),
      isTrue,
    );
    expect(
      preferences.getString(
        'ventio_assistant_consent_${provider.storageId}_$scope',
      ),
      'gemini-business-data-v3',
    );
  });
}
