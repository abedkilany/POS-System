import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_dialog.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'M03 replaying a saved conversation delete keeps the same empty state',
    () async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Delete this conversation twice.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Stored answer.',
        reports: const <Map<String, Object?>>[],
      );

      await history.deleteConversation(
        fixture.store,
        conversationId: exchange.conversationId,
      );
      final firstState = await history.listConversations(fixture.store);
      await history.deleteConversation(
        fixture.store,
        conversationId: exchange.conversationId,
      );
      final secondState = await history.listConversations(fixture.store);
      final turns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS turn_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();

      expect(firstState, isEmpty);
      expect(secondState, isEmpty);
      expect(turns.read<int>('turn_count'), 0);
    },
  );

  testWidgets(
    'M03 cancelling saved conversation deletion preserves persisted history',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Preserve this saved conversation.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Saved answer.',
        reports: const <Map<String, Object?>>[],
      );

      m03UseWideView(tester);
      await tester.pumpWidget(m03App(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => AssistantChatHistoryDialog.show(
                context,
                store: fixture.store,
                historyStore: history,
              ),
              child: const Text('open history'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open history'));
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatHistoryDialog)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('delete')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle();

      final conversations = await history.listConversations(fixture.store);
      expect(conversations, hasLength(1));
      expect(conversations.single.id, exchange.conversationId);
      final turns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS turn_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      expect(turns.read<int>('turn_count'), 2);
    },
  );
}
