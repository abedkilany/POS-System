import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-045.concurrency overlapping New Chat taps preserve saved history',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 conversation for overlapping New Chat taps.',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'Saved answer before concurrent New Chat actions.',
        reports: const <Map<String, Object?>>[],
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('M03 conversation for overlapping New Chat taps.'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Saved answer before concurrent New Chat actions.'),
        findsOneWidget,
      );

      final newChat = find.byTooltip(tr.text('assistant_new_chat'));
      await tester.tap(newChat);
      await tester.tap(newChat);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('assistant_new_chat')), findsOneWidget);
      expect(
        find.text('Saved answer before concurrent New Chat actions.'),
        findsNothing,
      );
      final counts = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(counts.read<int>('conversations'), 1);
      expect(counts.read<int>('turns'), 1);
      expect(await history.listConversations(fixture.store), hasLength(1));
    },
  );
}
