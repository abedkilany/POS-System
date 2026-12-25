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

  testWidgets(
    'provider model refresh reads the saved key and leaves it unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const storedKey = 'm03-saved-gemini-refresh-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        apiKey: storedKey,
      );
      final keyBefore = await AssistantProviderSettingsService.readApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
      );
      final captured = <http.Request>[];
      final client = MockClient((request) async {
        captured.add(request);
        return http.Response(
          jsonEncode(<String, Object?>{
            'models': <Object?>[
              <String, Object?>{
                'name': 'models/gemini-2.5-flash',
                'baseModelId': 'gemini-2.5-flash',
              },
            ],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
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
        await tester.tap(
          find.widgetWithText(
            OutlinedButton,
            tr.text('assistant_models_refresh'),
          ),
        );
        await tester.pumpAndSettle();

        expect(captured, hasLength(1));
        expect(captured.single.method, 'GET');
        expect(captured.single.url.path, '/v1beta/models');
        expect(captured.single.headers['x-goog-api-key'], storedKey);
        expect(
          tester.widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == tr.text('assistant_model'),
            ),
          ).controller!.text,
          'gemini-2.5-flash',
        );
        await tester.tap(
          find.widgetWithText(
            OutlinedButton,
            tr.text('assistant_models_refresh'),
          ),
        );
        await tester.pumpAndSettle();
        expect(captured, hasLength(2));
        expect(captured.last.method, captured.first.method);
        expect(captured.last.url, captured.first.url);
        expect(captured.last.headers['x-goog-api-key'], storedKey);
        expect(
          tester.widget<TextField>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is TextField &&
                  widget.decoration?.labelText == tr.text('assistant_model'),
            ),
          ).controller!.text,
          'gemini-2.5-flash',
        );
        expect(
          await AssistantProviderSettingsService.readApiKey(
            store: fixture.store,
            provider: AssistantProvider.gemini,
          ),
          keyBefore,
        );
      }, () => client);
    },
  );
}
