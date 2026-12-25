import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('M03 recovery readiness reports a too-short recovery key',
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
