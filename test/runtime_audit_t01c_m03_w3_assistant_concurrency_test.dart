import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/features/assistant/assistant_conversation_service.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/features/assistant/assistant_provider_transport.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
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
