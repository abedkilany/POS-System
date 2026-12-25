import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant history hides another user conversation from rename controls',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final history = AssistantChatHistoryStore();
      final ownerExchange = await history.beginExchange(
        fixture.store,
        userContent: 'M03 owner-only conversation title',
      );
      await history.completeExchange(
        fixture.store,
        exchangeId: ownerExchange.exchangeId,
        assistantContent: 'M03 owner-only answer',
        reports: const <AssistantJsonMap>[],
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-other-assistant-user',
          fullName: 'M03 other user',
          username: 'm03-other-assistant-user',
          passwordHash: '',
          roleId: 'm03-other-assistant-user',
        ),
        currentRole: 'm03-other-assistant-user',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.tap(find.byTooltip(tr.text('assistant_history_title')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('assistant_history_empty')), findsOneWidget);
      expect(find.text('M03 owner-only conversation title'), findsNothing);
      expect(find.text(tr.text('assistant_history_rename')), findsNothing);
      expect(find.text(tr.text('assistant_history_delete')), findsNothing);
      final conversationCount = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(conversationCount.read<int>('row_count'), 1);
    },
  );
}
