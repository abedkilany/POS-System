import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying a failed assistant exchange retry reuses its durable row',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Summarize the current stock position.',
    );
    await history.failExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
      friendlyMessage: 'Provider temporarily unavailable.',
    );

    final firstRetry = await history.retryExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
    );
    final secondRetry = await history.retryExchange(
      fixture.store,
      exchangeId: pending.exchangeId,
    );

    expect(firstRetry, isNotNull);
    expect(secondRetry, isNotNull);
    expect(firstRetry!.conversationId, pending.conversationId);
    expect(secondRetry!.conversationId, pending.conversationId);
    expect(firstRetry.exchangeId, pending.exchangeId);
    expect(secondRetry.exchangeId, pending.exchangeId);
    final turns = await fixture.database.customSelect(
      '''
      SELECT id, assistant_status FROM assistant_chat_turns
      WHERE id = ?
      ''',
      variables: <Variable<Object>>[Variable<String>(pending.exchangeId)],
    ).get();
    final conversations = await fixture.database.customSelect(
      'SELECT id FROM assistant_conversations WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(pending.conversationId)],
    ).get();
    expect(turns, hasLength(1));
    expect(turns.single.read<String>('assistant_status'), 'pending');
    expect(conversations, hasLength(1));
  });
}
