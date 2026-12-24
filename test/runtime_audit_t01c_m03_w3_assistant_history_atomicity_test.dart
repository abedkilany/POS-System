import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_dialog.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant history rename failure preserves the saved title',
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
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_reject_history_title_update
        BEFORE UPDATE OF title ON assistant_conversations
        WHEN OLD.id = '${pending.conversationId}'
        BEGIN SELECT RAISE(ABORT, 'M03 injected title update failure'); END;
      ''');

      await tester.pumpWidget(m03App(AssistantChatHistoryDialog(
        store: fixture.store,
        historyStore: history,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatHistoryDialog)),
      );
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('assistant_history_rename')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'M03 changed title');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('assistant_history_failed')), findsOneWidget);
      expect(
        await history.conversationTitle(
          fixture.store,
          conversationId: pending.conversationId,
        ),
        'M03 original history title',
      );
    },
  );
}
