import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-047.retry_idempotency replaying the same rename does not write again',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'R12 assistant rename replay conversation',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'R12 saved rename replay response',
        reports: const <AssistantJsonMap>[],
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      const renamedTitle = 'R12 replayed assistant title';

      Future<void> rename(String currentTitle) async {
        final row = find.ancestor(
          of: find.text(currentTitle),
          matching: find.byType(ListTile),
        );
        await tester.tap(
          find.descendant(
            of: row,
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(tr.text('assistant_history_rename')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), renamedTitle);
        await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
        await tester.pumpAndSettle();
      }

      await rename('R12 assistant rename replay conversation');
      final afterFirst = await fixture.database.customSelect(
        'SELECT title, updated_at FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );

      await rename(renamedTitle);
      await history.renameConversation(fixture.store,
        conversationId: exchange.conversationId, title: '  $renamedTitle  ');

      final afterReplay = await fixture.database.customSelect(
        'SELECT title, updated_at FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      expect(afterFirst.read<String>('title'), renamedTitle);
      expect(afterReplay.read<String>('title'), renamedTitle);
      expect(afterReplay.read<String>('updated_at'),
          afterFirst.read<String>('updated_at'));
    },
  );
}
