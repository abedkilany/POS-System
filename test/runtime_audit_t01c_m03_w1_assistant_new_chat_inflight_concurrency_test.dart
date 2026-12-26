import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'new assistant chat is blocked while the current exchange is in flight',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const apiKey = 'm03-assistant-inflight-concurrency-key';
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        apiKey: apiKey,
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        model: 'gemini-2.5-flash',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: AssistantProvider.gemini,
        granted: true,
      );

      final providerResponse = Completer<http.Response>();
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return providerResponse.future;
      });

      m03UseWideView(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          m03App(AssistantChatPage(store: fixture.store)),
        );
        await tester.pumpAndSettle();
        final tr = AppLocalizations.of(
          tester.element(find.byType(AssistantChatPage)),
        );
        final newChatButton = find.byTooltip(tr.text('assistant_new_chat'));
        await tester.enterText(
          find.byType(TextField),
          'M03 held response concurrency question',
        );
        await tester.tap(find.byTooltip(tr.text('assistant_send')));
        await tester.pump();

        expect(requests, hasLength(1));
        expect(requests.single.method, 'POST');
        expect(requests.single.url.path, '/v1beta/interactions');
        expect(requests.single.headers['x-goog-api-key'], apiKey);
        expect(tester.widget<IconButton>(newChatButton).onPressed, isNull);

        final beforeRelease = await fixture.database.customSelect('''
          SELECT c.id AS conversation_id, c.title,
                 t.assistant_status, t.user_content
          FROM assistant_conversations c
          JOIN assistant_chat_turns t ON t.conversation_id = c.id
        ''').get();
        expect(beforeRelease, hasLength(1));
        final originalConversationId =
            beforeRelease.single.read<String>('conversation_id');
        expect(
          beforeRelease.single.read<String>('assistant_status'),
          'pending',
        );
        expect(
          beforeRelease.single.read<String>('user_content'),
          'M03 held response concurrency question',
        );

        await tester.tap(newChatButton);
        await tester.pump();
        expect(tester.widget<IconButton>(newChatButton).onPressed, isNull);
        expect(
          find.text('M03 held response concurrency question'),
          findsOneWidget,
        );
        final whileHeld = await fixture.database.customSelect('''
          SELECT c.id AS conversation_id, t.assistant_status
          FROM assistant_conversations c
          JOIN assistant_chat_turns t ON t.conversation_id = c.id
        ''').get();
        expect(whileHeld, hasLength(1));
        expect(
          whileHeld.single.read<String>('conversation_id'),
          originalConversationId,
        );
        expect(whileHeld.single.read<String>('assistant_status'), 'pending');

        providerResponse.complete(http.Response(
          jsonEncode(<String, Object?>{
            'status': 'completed',
            'steps': <Object?>[
              <String, Object?>{
                'type': 'text',
                'text': 'M03 held provider response completed.',
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json',
          },
        ));
        await tester.pumpAndSettle();

        final afterRelease = await fixture.database.customSelect('''
          SELECT c.id AS conversation_id, t.assistant_status,
                 t.assistant_content
          FROM assistant_conversations c
          JOIN assistant_chat_turns t ON t.conversation_id = c.id
        ''').get();
        expect(afterRelease, hasLength(1));
        expect(
          afterRelease.single.read<String>('conversation_id'),
          originalConversationId,
        );
        expect(
          afterRelease.single.read<String>('assistant_status'),
          'completed',
        );
        expect(
          afterRelease.single.read<String>('assistant_content'),
          'M03 held provider response completed.',
        );
        expect(
          find.text('M03 held provider response completed.'),
          findsOneWidget,
        );
      }, () => client);
    },
  );
}
