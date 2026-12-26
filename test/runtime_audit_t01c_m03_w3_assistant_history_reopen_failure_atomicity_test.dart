import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 failed saved-conversation reopen leaves its pending exchange unchanged',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final pending = await history.beginExchange(
        fixture.store,
        userContent: 'M03 atomic reopen fixture question',
      );
      await fixture.database.customStatement('''
        CREATE TRIGGER fail_m03_reopen_interruption
        BEFORE UPDATE OF assistant_status ON assistant_chat_turns
        WHEN NEW.assistant_status = 'interrupted'
        BEGIN
          SELECT RAISE(ABORT, 'injected reopen interruption failure');
        END
      ''');

      await expectLater(
        history.loadConversation(
          fixture.store,
          conversationId: pending.conversationId,
        ),
        throwsA(anything),
      );

      final turn = await fixture.database.customSelect(
        'SELECT user_content AS userContent, assistant_status AS status '
        'FROM assistant_chat_turns WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.exchangeId),
        ],
      ).getSingle();
      final counts = await fixture.database.customSelect(
        'SELECT COUNT(*) AS turnCount FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).getSingle();
      expect(turn.read<String>('userContent'), 'M03 atomic reopen fixture question');
      expect(turn.read<String>('status'), 'pending');
      expect(counts.read<int>('turnCount'), 1);
    },
  );
}
