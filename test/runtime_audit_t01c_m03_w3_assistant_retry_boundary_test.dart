import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_dialog.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant chat blank question leaves history and settings untouched',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.byTooltip(tr.text('assistant_send')));
      await tester.pumpAndSettle();

      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(conversations.read<int>('row_count'), 0);
      expect(find.byType(AssistantChatPage), findsOneWidget);
      expect(find.byType(AssistantProviderSettingsPage), findsNothing);
    },
  );

  testWidgets(
    'M03 repeated assistant history rename keeps one stable conversation',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final pending = await history.beginExchange(
        fixture.store,
        userContent: 'M03 original history title',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: pending.exchangeId,
        assistantContent: 'M03 saved response',
        reports: const <AssistantJsonMap>[],
      );
      final beforeTurns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).getSingle();

      await tester.pumpWidget(m03App(AssistantChatHistoryDialog(
        store: fixture.store,
        historyStore: history,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatHistoryDialog)),
      );

      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr.text('assistant_history_rename')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'M03 idempotent history title',
        );
        await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
        await tester.pumpAndSettle();
      }

      final conversationRows = await fixture.database.customSelect(
        'SELECT id, title FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).get();
      final afterTurns = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_chat_turns '
        'WHERE conversation_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(pending.conversationId),
        ],
      ).getSingle();

      expect(conversationRows, hasLength(1));
      expect(conversationRows.single.read<String>('id'), pending.conversationId);
      expect(
        conversationRows.single.read<String>('title'),
        'M03 idempotent history title',
      );
      expect(
        afterTurns.read<int>('row_count'),
        beforeTurns.read<int>('row_count'),
      );
      expect(
        await history.conversationTitle(
          fixture.store,
          conversationId: pending.conversationId,
        ),
        'M03 idempotent history title',
      );
    },
  );
}
