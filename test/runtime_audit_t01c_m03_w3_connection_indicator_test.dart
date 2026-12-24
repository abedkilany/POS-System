import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 connection indicator refresh displays the local-only client role',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.localOnly,
        ),
      ))!;
      await tester.pumpWidget(
        m03App(Scaffold(body: HostConnectionIndicator(store: fixture.store))),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(HostConnectionIndicator)),
      );
      await tester.tap(find.byType(PopupMenuButton<void>));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('connection_role_client')), findsOneWidget);
      expect(find.text(tr.text('connection_state_disabled')), findsOneWidget);
    },
  );
}
