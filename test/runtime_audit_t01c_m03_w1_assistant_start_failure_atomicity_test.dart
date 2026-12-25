import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed assistant exchange insert leaves no turn but an orphan conversation',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final history = AssistantChatHistoryStore();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_assistant_turn
      BEFORE INSERT ON assistant_chat_turns
      BEGIN SELECT RAISE(ABORT, 'injected assistant turn failure'); END;
    ''');

    await expectLater(
      history.beginExchange(
        fixture.store,
        userContent: 'Record this isolated question.',
      ),
      throwsA(anything),
    );

    final conversationRows = await fixture.database.customSelect('''
      SELECT id, title FROM assistant_conversations
      WHERE title = 'Record this isolated question.'
    ''').get();
    final turnRows = await fixture.database.customSelect('''
      SELECT id FROM assistant_chat_turns
      WHERE user_content = 'Record this isolated question.'
    ''').get();
    expect(conversationRows, hasLength(1));
    expect(turnRows, isEmpty);
    final visible = await history.listConversations(fixture.store);
    final orphan = visible.singleWhere(
      (conversation) => conversation.title == 'Record this isolated question.',
    );
    expect(orphan.turnCount, 0);
  });
}
