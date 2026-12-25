import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('failed completion update preserves the existing pending exchange',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final history = AssistantChatHistoryStore();
    final pending = await history.beginExchange(
      fixture.store,
      userContent: 'Keep this question pending after the write fault.',
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_assistant_completion
      BEFORE UPDATE ON assistant_chat_turns
      WHEN NEW.id = '${pending.exchangeId}'
      BEGIN SELECT RAISE(ABORT, 'injected assistant completion failure'); END;
    ''');

    await expectLater(
      history.completeExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
        assistantContent: 'This answer must not be committed.',
        reports: const <AssistantJsonMap>[
          <String, Object?>{'tool': 'sales_summary'},
        ],
      ),
      throwsA(anything),
    );

    final turn = await fixture.database.customSelect(
      '''
      SELECT user_content, assistant_content, assistant_status, reports_json
      FROM assistant_chat_turns WHERE id = ?
      ''',
      variables: <Variable<Object>>[Variable<String>(pending.exchangeId)],
    ).getSingle();
    expect(turn.read<String>('user_content'),
        'Keep this question pending after the write fault.');
    expect(turn.read<String>('assistant_content'), isEmpty);
    expect(turn.read<String>('assistant_status'), 'pending');
    expect(turn.read<String>('reports_json'), '[]');
  });
}
