import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('completed assistant conversation is visible after store reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-chat-reopen-');
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/store.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Summarize this isolated report.',
    );
    await history.completeExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      assistantContent: 'The isolated report contains three rows.',
      reports: const <AssistantJsonMap>[
        <String, Object?>{
          'tool': 'sales_summary',
          'period': 'today',
          'data': <String, Object?>{'count': 3},
        },
      ],
    );

    await fixture.close();
    fixture = await M03Fixture.open(file: databaseFile);
    addTearDown(fixture.close);
    final reopenedHistory = AssistantChatHistoryStore();
    final conversations = await reopenedHistory.listConversations(fixture.store);
    final saved = conversations.singleWhere(
      (conversation) => conversation.id == pending.conversationId,
    );
    final exchanges = await reopenedHistory.loadConversation(
      fixture.store,
      conversationId: saved.id,
    );

    expect(saved.turnCount, 1);
    expect(exchanges, hasLength(1));
    expect(exchanges.single.id, pending.exchangeId);
    expect(exchanges.single.userContent, 'Summarize this isolated report.');
    expect(exchanges.single.assistantContent,
        'The isolated report contains three rows.');
    expect(exchanges.single.assistantStatus, 'complete');
    expect(exchanges.single.reports.single['data'], <String, Object?>{'count': 3});
  });
}
