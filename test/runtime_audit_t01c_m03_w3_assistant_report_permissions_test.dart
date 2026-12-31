import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_service.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant denies a configured question to an actor without report access',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const provider = AssistantProvider.gemini;
      await AssistantProviderSettingsService.saveApiKey(
        store: fixture.store,
        provider: provider,
        apiKey: 'M03-permission-fixture-key',
      );
      await AssistantProviderSettingsService.savePreferredProvider(
        store: fixture.store,
        provider: provider,
      );
      await AssistantProviderSettingsService.saveSelectedModel(
        store: fixture.store,
        provider: provider,
        model: 'gemini-2.0-flash',
      );
      await AssistantProviderSettingsService.setBusinessDataConsent(
        store: fixture.store,
        provider: provider,
        granted: true,
      );
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-assistant-no-report-access',
          fullName: 'M03 assistant restricted actor',
          username: 'm03-assistant-no-report-access',
          passwordHash: '',
          roleId: 'm03-assistant-no-report-access',
        ),
        currentRole: 'm03-assistant-no-report-access',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      expect(fixture.store.security.canViewSales, isFalse);
      expect(fixture.store.security.canViewPurchases, isFalse);
      expect(fixture.store.security.canViewExpenses, isFalse);
      expect(fixture.store.security.canViewCashBox, isFalse);
      expect(fixture.store.security.canViewAccounting, isFalse);
      expect(fixture.store.security.canViewInventory, isFalse);
      await tester.enterText(find.byType(TextField), 'Summarize this month.');
      await tester.tap(find.byTooltip(tr.text('assistant_send')));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('assistant_no_report_access')), findsOneWidget);
      expect(find.byType(AssistantChatPage), findsOneWidget);
      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(conversations.read<int>('row_count'), 0);
    },
  );
}
