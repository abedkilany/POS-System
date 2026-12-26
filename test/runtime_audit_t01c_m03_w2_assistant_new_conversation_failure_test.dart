import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'AUX-045.failure_atomicity failed first turn insert leaves an orphan conversation',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      final history = AssistantChatHistoryStore();
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_abort_new_assistant_turn_insert
        BEFORE INSERT ON assistant_chat_turns
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected initial assistant turn failure');
        END;
      ''');

      await expectLater(
        history.beginExchange(
          fixture.store,
          userContent: 'M03 first turn for failure-atomicity evidence.',
        ),
        throwsA(predicate<Object>(
          (error) => error
              .toString()
              .contains('M03 injected initial assistant turn failure'),
        )),
      );

      final durableRows = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(durableRows.read<int>('conversations'), 1);
      expect(durableRows.read<int>('turns'), 0);
      expect(await history.listConversations(fixture.store), isEmpty);
    },
  );
}
