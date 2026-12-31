import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 empty assistant question creates no conversation or exchange',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );

      await tester.tap(find.byTooltip(tr.text('assistant_send')));
      await tester.pumpAndSettle();

      expect(find.byType(AssistantChatPage), findsOneWidget);
      expect(find.text(tr.text('assistant_chat_empty')), findsOneWidget);
      final rows = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(rows.read<int>('conversations'), 0);
      expect(rows.read<int>('turns'), 0);
    },
  );

  testWidgets(
    'M03 repeating new chat leaves saved conversation cardinality unchanged',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 saved conversation for new-chat replay.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Persisted answer for replay witness.',
        reports: const <Map<String, Object?>>[],
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('M03 saved conversation for new-chat replay.'));
      await tester.pumpAndSettle();
      expect(find.text('Persisted answer for replay witness.'), findsOneWidget);

      final newChat = find.byTooltip(tr.text('assistant_new_chat'));
      await tester.tap(newChat);
      await tester.pumpAndSettle();
      await tester.tap(newChat);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('assistant_new_chat')), findsOneWidget);
      expect(find.text('Persisted answer for replay witness.'), findsNothing);
      expect(await history.listConversations(fixture.store), hasLength(1));
      final counts = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(counts.read<int>('conversations'), 1);
      expect(counts.read<int>('turns'), 1);
    },
  );
}
