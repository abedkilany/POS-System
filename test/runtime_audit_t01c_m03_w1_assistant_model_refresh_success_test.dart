import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'provider settings refresh displays the supported Gemini models from the selected provider',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      m03UseWideView(tester);
      http.Request? captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode(<String, Object?>{
            'models': <Object?>[
              <String, Object?>{
                'name': 'models/gemini-2.5-flash',
                'baseModelId': 'gemini-2.5-flash',
              },
              <String, Object?>{
                'name': 'models/gemini-2.5-pro',
                'baseModelId': 'gemini-2.5-pro',
              },
              <String, Object?>{
                'name': 'models/text-embedding-004',
                'baseModelId': 'text-embedding-004',
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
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
        await tester.enterText(
          find.widgetWithText(TextField, tr.text('assistant_api_key')),
          'm03-gemini-refresh-key',
        );
        await tester.tap(
          find.widgetWithText(
            OutlinedButton,
            tr.text('assistant_models_refresh'),
          ),
        );
        await tester.pumpAndSettle();

        expect(captured, isNotNull);
        expect(captured!.method, 'GET');
        expect(captured!.url.host, 'generativelanguage.googleapis.com');
        expect(captured!.url.path, '/v1beta/models');
        expect(captured!.headers['x-goog-api-key'], 'm03-gemini-refresh-key');

        final modelField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == tr.text('assistant_model'),
        );
        expect(tester.widget<TextField>(modelField).controller!.text,
            'gemini-2.5-flash');

        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        expect(find.text('gemini-2.5-flash'), findsWidgets);
        expect(find.text('gemini-2.5-pro'), findsOneWidget);
        expect(find.text('text-embedding-004'), findsNothing);
      }, () => client);
    },
  );
}
