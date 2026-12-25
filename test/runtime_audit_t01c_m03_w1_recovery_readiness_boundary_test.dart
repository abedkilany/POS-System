import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recovery readiness rejects a short Store Recovery Key', () async {
    final fixture = await M03Fixture.open();
    await fixture.store.runtime.updateIdentity(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'short'),
    );

    final readiness =
        await DisasterRecoveryService(fixture.store).assessReadiness();

    expect(readiness.checks['hostDevice'], isTrue);
    expect(readiness.checks['recoveryKey'], isFalse);
    expect(readiness.ready, isFalse);
  });

  testWidgets('M03 recovery readiness UI reports a too-short recovery key',
      (tester) async {
    m03UseWideView(tester);
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: 'short'),
    );

    await tester.pumpWidget(
      m03App(MaintenancePage(store: fixture.store)),
    );
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
      tester.element(find.byType(MaintenancePage)),
    );
    final readiness = find.widgetWithText(
      OutlinedButton,
      tr.text('disaster_recovery_readiness'),
    );
    await tester.tap(readiness);
    await tester.pumpAndSettle();

    expect(find.text(tr.text('disaster_recovery_not_ready')), findsOneWidget);
    expect(find.text(tr.text('recovery_check_recovery_key')), findsOneWidget);
    expect(fixture.store.runtime.identity.recoveryKey, 'short');
  });
}
