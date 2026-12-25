import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_conversation_service.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/features/assistant/assistant_provider_transport.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 overlapping assistant exchanges persist their own completion',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-concurrent-history-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      final bothRequestsReceived = Completer<void>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        if (requestCount == 2) bothRequestsReceived.complete();
        await bothRequestsReceived.future;
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final input = payload['input'] as List<dynamic>;
        final question =
            (input.last as Map<String, dynamic>)['content'] as String;
        return http.Response(
          jsonEncode(<String, Object?>{
            'output_text': 'M03 durable answer to $question',
            'output': <Object?>[],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);
      final history = AssistantChatHistoryStore();
      const firstQuestion = 'M03 concurrent persisted first question';
      const secondQuestion = 'M03 concurrent persisted second question';
      final firstPending = await history.beginExchange(
        fixture.store,
        userContent: firstQuestion,
      );
      final secondPending = await history.beginExchange(
        fixture.store,
        conversationId: firstPending.conversationId,
        userContent: secondQuestion,
      );

      final results = await Future.wait<AssistantConversationResult>([
        service.ask(
          store: fixture.store,
          provider: provider,
          model: 'gpt-4o-mini',
          question: firstQuestion,
        ),
        service.ask(
          store: fixture.store,
          provider: provider,
          model: 'gpt-4o-mini',
          question: secondQuestion,
        ),
      ]);
      await Future.wait<void>([
        history.completeExchange(
          fixture.store,
          exchangeId: firstPending.exchangeId,
          assistantContent: results[0].answer,
          reports: results[0].reports,
        ),
        history.completeExchange(
          fixture.store,
          exchangeId: secondPending.exchangeId,
          assistantContent: results[1].answer,
          reports: results[1].reports,
        ),
      ]);

      expect(requestCount, 2);
      final savedTurns = await history.loadConversation(
        fixture.store,
        conversationId: firstPending.conversationId,
      );
      expect(savedTurns, hasLength(2));
      expect(
        savedTurns
            .map((turn) => '${turn.userContent}|${turn.assistantContent}')
            .toSet(),
        <String>{
          '$firstQuestion|M03 durable answer to $firstQuestion',
          '$secondQuestion|M03 durable answer to $secondQuestion',
        },
      );
      expect(
        savedTurns.map((turn) => turn.assistantStatus).toSet(),
        <String>{'complete'},
      );
    },
  );

  testWidgets(
    'M03 overlapping assistant questions each receive their provider response',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-concurrency-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      final bothRequestsReceived = Completer<void>();
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        if (requestCount == 2) bothRequestsReceived.complete();
        await bothRequestsReceived.future;
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final input = payload['input'] as List<dynamic>;
        final lastMessage = input.last as Map<String, dynamic>;
        final question = lastMessage['content'] as String;
        return http.Response(
          jsonEncode(<String, Object?>{
            'output_text': 'M03 answer to $question',
            'output': <Object?>[],
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);

      final results = await Future.wait<AssistantConversationResult>([
        service.ask(
          store: fixture.store,
          provider: provider,
          model: 'gpt-4o-mini',
          question: 'M03 first concurrent question',
        ),
        service.ask(
          store: fixture.store,
          provider: provider,
          model: 'gpt-4o-mini',
          question: 'M03 second concurrent question',
        ),
      ]);

      expect(requestCount, 2);
      expect(
        results.map((result) => result.answer).toSet(),
        <String>{
          'M03 answer to M03 first concurrent question',
          'M03 answer to M03 second concurrent question',
        },
      );
      final savedConversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(savedConversations.read<int>('row_count'), 0);
    },
  );
}
