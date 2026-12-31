import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('manual refresh recovers from malformed persisted identity',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    m03UseWideView(tester);
    final identityBefore = fixture.store.runtime.identity;
    await tester.pumpWidget(
      m03App(MainShell(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )),
    );
    await tester.pumpAndSettle();
    await LocalDatabaseService.setString('app_identity_v1', 'malformed identity');

    final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
    await tester.tap(find.byTooltip(tr.text('refresh')));
    await tester.pumpAndSettle();

    expect(fixture.store.runtime.identity.storeId, isEmpty);
    expect(fixture.store.runtime.identity.deviceId, isNotEmpty);
    expect(fixture.store.runtime.identity.deviceId, identityBefore.deviceId);
    expect(find.byTooltip(tr.text('refresh')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip(tr.text('refresh')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
