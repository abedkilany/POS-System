import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/assistant/assistant_chat_history_store.dart';
import 'package:ventio/features/assistant/assistant_chat_page.dart';
import 'package:ventio/models/app_user.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('AUD-T01C-R19-AUX045 unprivileged local New Chat leaves another actor persisted history unchanged', (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    final history = AssistantChatHistoryStore();
    const privateText = 'Privileged fixture conversation must stay private';
    await tester.runAsync(() async {
      final pending = await history.beginExchange(fixture.store, userContent: privateText);
      await history.completeExchange(fixture.store,
          exchangeId: pending.exchangeId, assistantContent: 'Protected fixture result', reports: []);
    });
    Future<List<Map<String, Object?>>> snapshot() async => [
      ...(await fixture.database.customSelect('SELECT * FROM assistant_conversations ORDER BY id').get()).map((r) => r.data),
      ...(await fixture.database.customSelect('SELECT * FROM assistant_chat_turns ORDER BY id').get()).map((r) => r.data),
    ];
    final before = (await tester.runAsync(snapshot))!;
    expect(before, hasLength(2));
    await tester.runAsync(() async {
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(id: 'r19-no-grants', fullName: 'No grants',
            username: 'r19-no-grants', passwordHash: '', roleId: 'r19-no-grants'),
        currentRole: 'No grants', permissions: const <String>{}, rememberLogin: false,
      );
    });
    await tester.pumpWidget(m03App(AssistantChatPage(store: fixture.store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(AssistantChatPage)));
    final field = find.byType(TextField);
    await tester.enterText(field, 'Own local draft');
    await tester.tap(find.byTooltip(tr.text('assistant_new_chat')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.textContaining(privateText), findsNothing);
    expect(await tester.runAsync(snapshot), before);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
