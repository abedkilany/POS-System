import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 settings-view actor can open provider setup from assistant chat',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-assistant-settings-view',
          fullName: 'M03 settings viewer',
          username: 'm03-assistant-settings-view',
          passwordHash: '',
          roleId: 'm03-assistant-settings-view',
        ),
        currentRole: 'm03-assistant-settings-view',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      expect(fixture.store.security.hasPermission(AppPermission.settingsView), isTrue);
      expect(fixture.store.security.hasPermission(AppPermission.settingsManage), isFalse);
      await tester.enterText(find.byType(TextField), 'Show the weekly summary.');
      await tester.tap(find.byTooltip(tr.text('assistant_send')));
      await tester.pumpAndSettle();

      expect(find.byType(AssistantProviderSettingsPage), findsOneWidget);
      expect(find.text(tr.text('assistant_settings_title')), findsOneWidget);
      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(conversations.read<int>('row_count'), 0);
    },
  );
}
