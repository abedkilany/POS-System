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
    'M03 replaying the same history rename updates its timestamp again',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 assistant rename replay conversation',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'M03 saved rename replay response',
        reports: const <AssistantJsonMap>[],
      );

      await tester.pumpWidget(
        m03App(AssistantChatPage(store: fixture.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      const renamedTitle = 'M03 replayed assistant title';

      Future<void> renameAgain() async {
        final titleFinder = find.text(renamedTitle);
        final row = find.ancestor(of: titleFinder, matching: find.byType(ListTile));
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

      final originalTitle = find.text('M03 assistant rename replay conversation');
      final originalRow =
          find.ancestor(of: originalTitle, matching: find.byType(ListTile));
      await tester.tap(
        find.descendant(
          of: originalRow,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('assistant_history_rename')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), renamedTitle);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();
      final afterFirst = await fixture.database.customSelect(
        'SELECT title, updated_at FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );

      await renameAgain();

      final afterReplay = await fixture.database.customSelect(
        'SELECT title, updated_at FROM assistant_conversations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(exchange.conversationId),
        ],
      ).getSingle();
      expect(afterFirst.read<String>('title'), renamedTitle);
      expect(afterReplay.read<String>('title'), renamedTitle);
      expect(afterReplay.read<String>('updated_at'),
          isNot(afterFirst.read<String>('updated_at')));
    },
  );
}
