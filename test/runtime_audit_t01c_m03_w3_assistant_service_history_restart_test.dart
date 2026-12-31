import 'dart:convert';
import 'dart:io';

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
    'M03 assistant service result saved in history survives SQLite reopen',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-assistant-history-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      const provider = AssistantProvider.openAi;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-history-restart-test-key',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      final client = MockClient((_) async => http.Response(
            jsonEncode(<String, Object?>{
              'status': 'completed',
              'output_text': 'M03 durable assistant answer',
              'output': <Object?>[],
            }),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          ));
      final service = AssistantConversationService(
        transport: AssistantProviderTransport(client: client),
      );
      addTearDown(service.close);
      final history = AssistantChatHistoryStore();
      const question = 'M03 persisted assistant history question';
      final pending = await history.beginExchange(
        fixture.store,
        userContent: question,
      );
      final result = await service.ask(
        store: fixture.store,
        provider: provider,
        model: 'gpt-4o-mini',
        question: question,
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
        assistantContent: result.answer,
        reports: result.reports,
      );
      final conversationId = pending.conversationId;
      await fixture.close();

      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureValues,
        ),
      ))!;
      final reopenedHistory = AssistantChatHistoryStore();
      final conversations = await reopenedHistory.listConversations(fixture.store);
      final savedTurns = await reopenedHistory.loadConversation(
        fixture.store,
        conversationId: conversationId,
      );

      expect(conversations, hasLength(1));
      expect(conversations.single.id, conversationId);
      expect(conversations.single.turnCount, 1);
      expect(savedTurns, hasLength(1));
      expect(savedTurns.single.userContent, question);
      expect(savedTurns.single.assistantContent, 'M03 durable assistant answer');
      expect(savedTurns.single.assistantStatus, 'complete');
    },
  );
}
