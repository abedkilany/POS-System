import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'AUX-045.permissions actor without grants can clear a new-chat draft',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-assistant-new-chat-no-grants',
          fullName: 'M03 assistant actor without grants',
          username: 'm03-assistant-new-chat-no-grants',
          passwordHash: '',
          roleId: 'm03-assistant-new-chat-no-grants',
        ),
        currentRole: 'M03 assistant actor without grants',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      final question = find.byType(TextField);
      await tester.enterText(question, 'Draft text for a restricted actor.');
      expect(tester.widget<TextField>(question).controller!.text,
          'Draft text for a restricted actor.');
      expect(fixture.store.security.hasPermission(AppPermission.settingsView),
          isFalse);

      final newChat = find.byTooltip(tr.text('assistant_new_chat'));
      expect(newChat, findsOneWidget);
      expect(tester.widget<IconButton>(newChat).onPressed, isNotNull);
      await tester.tap(newChat);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(question).controller!.text, isEmpty);
      expect(find.byType(AssistantChatPage), findsOneWidget);
      final counts = await fixture.database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM assistant_conversations) AS conversations,
          (SELECT COUNT(*) FROM assistant_chat_turns) AS turns
      ''').getSingle();
      expect(counts.read<int>('conversations'), 0);
      expect(counts.read<int>('turns'), 0);
    },
  );
}
