import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/disaster_recovery_service.dart';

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
}
