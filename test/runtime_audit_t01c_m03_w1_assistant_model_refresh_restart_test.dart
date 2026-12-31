import 'dart:convert';
import 'dart:io';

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

  testWidgets('model refresh preserves selected model and key after store reopen',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp('m03-model-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    const selectedModel = 'gemini-2.5-pro';
    const apiKey = 'm03-model-refresh-restart-key';
    await AssistantProviderSettingsService.saveSelectedModel(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      model: selectedModel,
    );
    await AssistantProviderSettingsService.saveApiKey(
      store: fixture.store,
      provider: AssistantProvider.gemini,
      apiKey: apiKey,
    );

    m03UseWideView(tester);
    final client = MockClient((_) async => http.Response(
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
            ],
          }),
          200,
          headers: const {'content-type': 'application/json'},
        ));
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
      expect(tester.widget<TextField>(modelField).controller!.text, selectedModel);
    }, () => client);

    await tester.pumpWidget(const SizedBox.shrink());
    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(fixture.close);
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
      apiKey,
    );
  });
}
