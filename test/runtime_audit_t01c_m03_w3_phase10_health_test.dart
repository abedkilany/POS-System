import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/phase10_health_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Phase 10 health check returns the initialized database checks',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final report = await Phase10HealthService(fixture.store).run(deep: false);
      final ids = report.checks.map((check) => check.id).toSet();

      expect(report.generatedAt.isUtc, isTrue);
      expect(ids, containsAll([
        'phase10_sqlite_integrity',
        'phase10_foreign_keys',
        'phase10_audit_chain',
        'phase10_business_data',
        'phase10_inventory_traceability',
        'phase10_accounting_integrity',
      ]));
      expect(ids, isNot(contains('phase10_sqlite_unavailable')));
    },
  );
}
