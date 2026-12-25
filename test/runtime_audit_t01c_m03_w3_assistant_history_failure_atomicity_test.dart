import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<List<Map<String, Object?>>> _savedConversationState(
  M03Fixture fixture,
  String conversationId,
) async {
  final rows = await fixture.database.customSelect(
    'SELECT c.id AS conversation_id, c.title, '
    'c.updated_at AS conversation_updated_at, t.id AS turn_id, '
    't.assistant_status, t.updated_at AS turn_updated_at '
    'FROM assistant_conversations c JOIN assistant_chat_turns t '
    'ON t.conversation_id = c.id WHERE c.id = ?',
    variables: <Variable<Object>>[Variable<String>(conversationId)],
  ).get();
  return rows.map((row) => row.data).toList(growable: false);
}

void main() {
  testWidgets(
    'M03 failed pending-turn recovery leaves conversation rows unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final pending = await history.beginExchange(
        fixture.store,
        userContent: 'M03 interrupted assistant recovery fixture',
      );
      final before = await _savedConversationState(
        fixture,
        pending.conversationId,
      );
      expect(before, hasLength(1));
      expect(before.single['assistant_status'], 'pending');
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_pending_turn_recovery
        BEFORE UPDATE ON assistant_chat_turns
        WHEN NEW.assistant_status = 'interrupted'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected pending-turn recovery failure');
        END;
      ''');

      await expectLater(
        history.loadConversation(
          fixture.store,
          conversationId: pending.conversationId,
        ),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('M03 injected pending-turn recovery failure'))),
      );

      expect(
        await _savedConversationState(fixture, pending.conversationId),
        before,
      );
    },
  );
}
