import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/features/assistant/assistant_provider_settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 assistant chat blank question leaves history and settings untouched',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(
        tester.element(find.byType(AssistantChatPage)),
      );
      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.byTooltip(tr.text('assistant_send')));
      await tester.pumpAndSettle();

      final conversations = await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM assistant_conversations',
      ).getSingle();
      expect(conversations.read<int>('row_count'), 0);
      expect(find.byType(AssistantChatPage), findsOneWidget);
      expect(find.byType(AssistantProviderSettingsPage), findsNothing);
    },
  );
}
