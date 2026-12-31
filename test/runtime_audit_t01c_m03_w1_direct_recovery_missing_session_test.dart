import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct business recovery without an account token stops before confirmation or writes',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final identityBefore = fixture.store.runtime.identity.toJson();
      final directBefore = VpsControlPlaneSettings.load().toJson();

      await tester.pumpWidget(m03App(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                SettingsBackupActions.recoverStoreData(context, fixture.store),
            child: const Text('Attempt Direct business recovery'),
          ),
        ),
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.text('Attempt Direct business recovery')),
      );

      await tester.tap(find.text('Attempt Direct business recovery'));
      await tester.pumpAndSettle();

      expect(find.text(tr.text('online_account_session_required')), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(VpsControlPlaneSettings.load().toJson(), directBefore);
    },
  );
}
