import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_dialog.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'M03 deleting an unknown conversation leaves owned history unchanged',
    () async {
      final fixture = await M03Fixture.open();
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Keep the real conversation when the target is missing.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'This conversation is the control.',
        reports: const <Map<String, Object?>>[],
      );

      await history.deleteConversation(
        fixture.store,
        conversationId: 'm03-w2-no-such-conversation',
      );

      final conversations = await history.listConversations(fixture.store);
      final turns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS turn_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      expect(conversations.map((item) => item.id), [exchange.conversationId]);
      expect(turns.read<int>('turn_count'), 1);
    },
  );

  test(
    'M03 concurrent deletes of one saved conversation leave no orphan turns',
    () async {
      final fixture = await M03Fixture.open();
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Delete this conversation concurrently.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'One saved answer.',
        reports: const <Map<String, Object?>>[],
      );

      await Future.wait<void>(<Future<void>>[
        history.deleteConversation(
          fixture.store,
          conversationId: exchange.conversationId,
        ),
        history.deleteConversation(
          fixture.store,
          conversationId: exchange.conversationId,
        ),
      ]);

      expect(await history.listConversations(fixture.store), isEmpty);
      final rows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      expect(rows.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 failed conversation delete preserves the conversation and its turns',
    () async {
      final fixture = await M03Fixture.open();
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Preserve this conversation when delete fails.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Preserve this turn when delete fails.',
        reports: const <Map<String, Object?>>[],
      );
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_w2_reject_assistant_conversation_delete
        BEFORE DELETE ON assistant_conversations
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected assistant history delete failure');
        END;
      ''');

      await expectLater(
        history.deleteConversation(
          fixture.store,
          conversationId: exchange.conversationId,
        ),
        throwsA(predicate<Object>(
          (error) => error
              .toString()
              .contains('M03 injected assistant history delete failure'),
        )),
      );
      final conversations = await history.listConversations(fixture.store);
      final turns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS turn_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();

      expect(conversations, hasLength(1));
      expect(conversations.single.id, exchange.conversationId);
      expect(turns.read<int>('turn_count'), 1);
    },
  );

  testWidgets(
    'M03 deleted assistant conversation remains absent after file reopen',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'm03-w2-assistant-delete-restart-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/assistant.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(() => fixture.close());
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'Delete before reopening the SQLite fixture.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'This answer should remain deleted.',
        reports: const <Map<String, Object?>>[],
      );
      await history.deleteConversation(
        fixture.store,
        conversationId: exchange.conversationId,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final reopenedHistory = AssistantChatHistoryStore();
      final conversations = await reopenedHistory.listConversations(
        fixture.store,
      );
      final rows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();

      expect(conversations, isEmpty);
      expect(rows.read<int>('row_count'), 0);
    },
  );

  test(
    'M03 replaying a saved conversation delete keeps the same empty state',
    () async {
      final fixture = await M03Fixture.open();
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

  testWidgets(
    'M03 other user cannot see or delete a saved conversation',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final ownerExchange = await history.beginExchange(
        fixture.store,
        userContent: 'Owner scoped deletion fixture.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: ownerExchange.exchangeId,
        assistantContent: 'Owner only answer.',
        reports: const <Map<String, Object?>>[],
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w2-non-owner',
          fullName: 'M03 non owner',
          username: 'm03-w2-non-owner',
          passwordHash: '',
          roleId: 'm03-w2-non-owner',
        ),
        currentRole: 'm03-w2-non-owner',
        permissions: const <String>{},
        rememberLogin: false,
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
      expect(find.text(tr.text('assistant_history_empty')), findsOneWidget);
      expect(find.text('Owner scoped deletion fixture.'), findsNothing);
      expect(find.byTooltip(tr.text('assistant_history_options')), findsNothing);
      final stored = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(ownerExchange.conversationId),
        ],
      ).getSingle();
      expect(stored.read<int>('row_count'), 1);
    },
  );
}
