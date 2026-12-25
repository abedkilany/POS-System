import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<List<Map<String, Object?>>> _conversationRows(
  M03Fixture fixture,
  String conversationId,
) async {
  final conversation = await fixture.database.customSelect(
    'SELECT id, title, created_at, updated_at FROM assistant_conversations '
    'WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(conversationId)],
  ).get();
  final turns = await fixture.database.customSelect(
    'SELECT id, user_content, assistant_content, assistant_status, created_at, updated_at '
    'FROM assistant_chat_turns WHERE conversation_id = ? ORDER BY created_at, id',
    variables: <Variable<Object>>[Variable<String>(conversationId)],
  ).get();
  return <Map<String, Object?>>[
    ...conversation.map((row) => <String, Object?>{'kind': 'conversation', ...row.data}),
    ...turns.map((row) => <String, Object?>{'kind': 'turn', ...row.data}),
  ];
}

Future<void> _openSavedConversation(
  WidgetTester tester,
  AppLocalizations tr,
  String title,
) async {
  await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'M03 repeated pending-turn retry reuses the saved exchange identity',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final pending = await history.beginExchange(
        fixture.store,
        userContent: 'M03 retry identity question',
      );
      await history.failExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
        friendlyMessage: 'M03 prior attempt failed',
      );

      final firstRetry = await history.retryExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
      );
      final replayedRetry = await history.retryExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
      );

      expect(firstRetry?.exchangeId, pending.exchangeId);
      expect(replayedRetry?.exchangeId, pending.exchangeId);
      final turns = await fixture.database.customSelect(
        'SELECT id, assistant_content, assistant_status '
        'FROM assistant_chat_turns WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).get();
      expect(turns, hasLength(1));
      expect(turns.single.read<String>('id'), pending.exchangeId);
      expect(turns.single.read<String>('assistant_content'), isEmpty);
      expect(turns.single.read<String>('assistant_status'), 'pending');
    },
  );

  testWidgets(
    'M03 reopening the same saved assistant conversation does not duplicate history',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      const title = 'M03 replayable saved conversation';
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 saved user request',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'M03 saved assistant response',
        reports: const <AssistantJsonMap>[],
      );
      await history.renameConversation(
        fixture.store,
        conversationId: exchange.conversationId,
        title: title,
      );
      final before = await _conversationRows(fixture, exchange.conversationId);
      expect(before, hasLength(2));

      await tester.pumpWidget(
        m03App(AssistantChatPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await _openSavedConversation(tester, tr, title);
      expect(find.text('M03 saved user request'), findsOneWidget);
      expect(find.text('M03 saved assistant response'), findsOneWidget);
      await _openSavedConversation(tester, tr, title);

      expect(find.text('M03 saved user request'), findsOneWidget);
      expect(find.text('M03 saved assistant response'), findsOneWidget);
      expect(await _conversationRows(fixture, exchange.conversationId), before);
      final counts = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[Variable<String>(exchange.conversationId)],
      ).getSingle();
      expect(counts.read<int>('row_count'), 1);
    },
  );
  testWidgets(
    'M03 concurrent assistant conversation renames keep one saved conversation',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 concurrent rename source conversation',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'M03 concurrent rename saved response',
        reports: const <AssistantJsonMap>[],
      );
      final beforeTurns = await fixture.database.customSelect(
        'SELECT id, user_content, assistant_content FROM assistant_chat_turns '
        'WHERE conversation_id = ? ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).get();

      await Future.wait<void>([
        history.renameConversation(
          fixture.store,
          conversationId: exchange.conversationId,
          title: 'M03 concurrent rename A',
        ),
        history.renameConversation(
          fixture.store,
          conversationId: exchange.conversationId,
          title: 'M03 concurrent rename B',
        ),
      ]);

      final rows = await fixture.database.customSelect(
        'SELECT id, title, updated_at FROM assistant_conversations '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).get();
      expect(rows, hasLength(1));
      expect(
        <String>{'M03 concurrent rename A', 'M03 concurrent rename B'},
        contains(rows.single.read<String>('title')),
      );
      expect(rows.single.read<String>('updated_at'), isNotEmpty);
      final afterTurns = await fixture.database.customSelect(
        'SELECT id, user_content, assistant_content FROM assistant_chat_turns '
        'WHERE conversation_id = ? ORDER BY id',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).get();
      expect(afterTurns.map((row) => row.data).toList(),
          beforeTurns.map((row) => row.data).toList());
    },
  );
}
