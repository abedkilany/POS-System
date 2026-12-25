import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('empty provider model response preserves saved configuration',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    const selectedModel = 'gemini-2.5-flash';
    const savedKey = 'm03-empty-models-key';
    await AssistantProviderSettingsService.saveSelectedModel(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      model: selectedModel,
    );
    await AssistantProviderSettingsService.saveApiKey(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      apiKey: savedKey,
    );
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode(<String, Object?>{'models': <Object?>[]}),
        200,
        headers: const {'content-type': 'application/json'},
      );
    });

    await http.runWithClient(() async {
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

      final modelField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('assistant_model'),
      );
      expect(requests, hasLength(1));
      expect(tester.widget<TextField>(modelField).controller!.text, selectedModel);
      expect(
        await AssistantProviderSettingsService.readSelectedModel(
          store: fixture.store,
          provider: AssistantProvider.gemini,
        ),
        selectedModel,
      );
      expect(
        await AssistantProviderSettingsService.readApiKey(
          store: fixture.store,
          provider: AssistantProvider.gemini,
        ),
        savedKey,
      );
    }, () => client);
  });
}
