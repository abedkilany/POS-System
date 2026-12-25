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

  testWidgets(
    'failed model refresh preserves the saved model and provider key',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const savedModel = 'gemini-2.5-flash';
      const savedKey = 'm03-model-refresh-failure-key';
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        model: savedModel,
      );
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        apiKey: savedKey,
      );
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"error":"provider unavailable"}', 503);
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(AssistantProviderSettingsPage(store: fixture.store)),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(AssistantProviderSettingsPage)),
        );
        final modelField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('assistant_model'),
        );
        expect(tester.widget<TextField>(modelField).controller!.text, savedModel);

        await tester.tap(
          find.widgetWithText(
            OutlinedButton,
            tr.text('assistant_models_refresh'),
          ),
        );
        await tester.pumpAndSettle();

        expect(requests, hasLength(1));
        expect(requests.single.headers['x-goog-api-key'], savedKey);
        expect(tester.widget<TextField>(modelField).controller!.text, savedModel);
        expect(
          await AssistantProviderSettingsService.readSelectedModel(
            store: fixture.store,
            provider: AssistantProvider.gemini,
          ),
          savedModel,
        );
        expect(
          await AssistantProviderSettingsService.readApiKey(
            store: fixture.store,
            provider: AssistantProvider.gemini,
          ),
          savedKey,
        );
      }, () => client);
    },
  );
}
