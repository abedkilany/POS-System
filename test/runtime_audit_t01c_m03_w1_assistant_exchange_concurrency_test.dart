import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping assistant exchanges retain both turns in one conversation',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final history = AssistantChatHistoryStore();
    final first = await history.beginExchange(
      fixture.store,
      userContent: 'Initial stock question.',
    );
    final concurrent = await Future.wait(<Future<AssistantPendingExchange>>[
      history.beginExchange(
        fixture.store,
        conversationId: first.conversationId,
        userContent: 'Check the low stock items.',
      ),
      history.beginExchange(
        fixture.store,
        conversationId: first.conversationId,
        userContent: 'Check recent stock movements.',
      ),
    ]);

    expect(concurrent, hasLength(2));
    expect(concurrent.map((exchange) => exchange.exchangeId).toSet(),
        hasLength(2));
    expect(
      concurrent.every((exchange) => exchange.conversationId == first.conversationId),
      isTrue,
    );
    final rows = await fixture.database.customSelect(
      '''
      SELECT id, user_content FROM assistant_chat_turns
      WHERE conversation_id = ?
      ORDER BY user_content
      ''',
      variables: <Variable<Object>>[Variable<String>(first.conversationId)],
    ).get();
    expect(rows, hasLength(3));
    expect(
      rows.map((row) => row.read<String>('user_content')).toSet(),
      <String>{
        'Initial stock question.',
        'Check the low stock items.',
        'Check recent stock movements.',
      },
    );
  });
}
