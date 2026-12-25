import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant history rename survives a fresh database reopen',
    (tester) async {
      m03UseWideView(tester);
      final root = Directory.systemTemp.createTempSync('m03-history-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile =
          File('${root.path}${Platform.pathSeparator}store.sqlite');
      final original = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final history = AssistantChatHistoryStore();
      final exchange = await history.beginExchange(
        original.store,
        userContent: 'M03 original saved conversation title',
      );
      await history.completeExchange(
        original.store,
        exchangeId: exchange.exchangeId,
        assistantContent: 'M03 saved assistant response',
        reports: const <AssistantJsonMap>[],
      );

      await tester.pumpWidget(
        m03App(AssistantChatPage(store: original.store)),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();
      final originalTitle = find.text('M03 original saved conversation title');
      final conversationRow =
          find.ancestor(of: originalTitle, matching: find.byType(ListTile));
      await tester.tap(
        find.descendant(
          of: conversationRow,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('assistant_history_rename')));
      await tester.pumpAndSettle();
      const renamedTitle = 'M03 renamed conversation after restart';
      await tester.enterText(find.byType(TextField), renamedTitle);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(find.text(renamedTitle), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await original.close();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final persisted =
          await AssistantChatHistoryStore().listConversations(reopened.store);

      expect(persisted, hasLength(1));
      expect(persisted.single.title, renamedTitle);
      expect(persisted.single.turnCount, 2);
    },
  );
}
