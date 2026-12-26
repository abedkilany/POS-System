import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Assistant page saves the failed exchange after provider rejection',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.gemini;
      const userQuestion = 'M03 page-level provider failure question';

      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-page-provider-failure-test-key',
      );
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: provider,
        model: 'gemini-2.0-flash',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );

      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        expect(request.method, 'POST');
        return http.Response(
          jsonEncode(<String, Object?>{
            'error': <String, Object?>{
              'message': 'M03 injected provider unavailable response',
            },
          }),
          503,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
        );
      });

      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(AssistantChatPage(store: fixture.store)),
        );
        await tester.pumpAndSettle();

        final tr = AppLocalizations.of(
          tester.element(find.byType(AssistantChatPage)),
        );
        await tester.enterText(find.byType(TextField), userQuestion);
        await tester.tap(find.byTooltip(tr.text('assistant_send')));
        await tester.pumpAndSettle();

        expect(requestCount, 1);
        expect(find.text(tr.text('assistant_error_provider_unavailable')),
            findsOneWidget);

        final conversations = await fixture.database.customSelect(
          'SELECT COUNT(*) AS row_count FROM assistant_conversations',
        ).getSingle();
        expect(conversations.read<int>('row_count'), 1);

        final turns = await fixture.database.customSelect(
          'SELECT user_content, assistant_content, assistant_status '
          'FROM assistant_chat_turns',
        ).get();
        expect(turns, hasLength(1));
        expect(turns.single.read<String>('user_content'), userQuestion);
        expect(turns.single.read<String>('assistant_content'),
            tr.text('assistant_error_provider_unavailable'));
        expect(turns.single.read<String>('assistant_status'), 'failed');
      }, () => client);
    },
  );
}
