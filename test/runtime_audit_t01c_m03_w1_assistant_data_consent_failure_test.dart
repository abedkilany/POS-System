import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _FailingConsentPreferencesStore extends SharedPreferencesStorePlatform {
  final values = <String, Object>{};

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: 'flutter.')),
      );

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final filter = parameters.filter;
    return <String, Object>{
      for (final entry in values.entries)
        if (entry.key.startsWith(filter.prefix) &&
            (filter.allowList == null ||
                filter.allowList!.contains(entry.key)))
          entry.key: entry.value,
    };
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key.startsWith('ventio_assistant_consent_')) {
      throw StateError('fixture preference write failure');
    }
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }

  @override
  Future<bool> clear() => clearWithParameters(
        ClearParameters(filter: PreferencesFilter(prefix: 'flutter.')),
      );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final filter = parameters.filter;
    values.removeWhere((key, _) =>
        key.startsWith(filter.prefix) &&
        (filter.allowList == null || filter.allowList!.contains(key)));
    return true;
  }
}

void main() {
  testWidgets('failed consent persistence rolls back the visible switch',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final previousPreferencesStore = SharedPreferencesStorePlatform.instance;
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    final failedStore = _FailingConsentPreferencesStore();
    SharedPreferencesStorePlatform.instance = failedStore;
    addTearDown(() {
      SharedPreferencesStorePlatform.instance = previousPreferencesStore;
    });

    m03UseWideView(tester);
    await tester.pumpWidget(
      m03App(AssistantProviderSettingsPage(store: fixture.store)),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(AssistantProviderSettingsPage)),
    );
    final sharing = find.widgetWithText(
      SwitchListTile,
      tr.text('assistant_data_sharing'),
    );
    await tester.tap(sharing);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(sharing).value, isFalse);
    expect(find.text(tr.text('assistant_action_failed')), findsOneWidget);
    expect(
      failedStore.values.keys
          .where((key) => key.startsWith('ventio_assistant_consent_')),
      isEmpty,
    );
  });
}
