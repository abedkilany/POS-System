import 'dart:async';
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
    'provider model refresh suppresses overlapping requests while loading',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const storedKey = 'm03-saved-gemini-concurrency-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        apiKey: storedKey,
      );
      final response = Completer<http.Response>();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return response.future;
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
        final refreshButton = find.widgetWithText(
          OutlinedButton,
          tr.text('assistant_models_refresh'),
        );
        await tester.tap(refreshButton);
        await tester.pump();

        expect(requests, hasLength(1));
        expect(tester.widget<OutlinedButton>(refreshButton).onPressed, isNull);
        await tester.tap(refreshButton);
        await tester.pump();
        expect(requests, hasLength(1));

        response.complete(http.Response(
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
        ));
        await tester.pumpAndSettle();
        expect(requests, hasLength(1));
        expect(requests.single.method, 'GET');
        expect(requests.single.headers['x-goog-api-key'], storedKey);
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
          storedKey,
        );
      }, () => client);
    },
  );
}
