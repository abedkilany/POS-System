import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/features/maintenance/maintenance_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _count(M03Fixture fixture, String table) async =>
    (await fixture.database.customSelect(
      'SELECT COUNT(*) AS row_count FROM $table',
    ).getSingle()).read<int>('row_count');

void main() {
  testWidgets(
    'M03 maintenance health check reports cross-module checks without changing stored rows',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final before = <String, int>{
        for (final table in [
          'products',
          'sales',
          'purchases',
          'stock_movements',
          'account_transactions',
          'audit_logs',
        ])
          table: await _count(fixture, table),
      };

      final summary = await MaintenanceService(fixture.store).runHealthCheck(
        deep: false,
      );
      final production =
          summary.databaseDetails['phase10ProductionHealth'] as Map<String, dynamic>;
      final checks = (production['checks'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final checkIds = checks.map((check) => check['id']).toSet();
      expect(checkIds, containsAll([
        'phase10_sqlite_integrity',
        'phase10_audit_chain',
        'phase10_business_data',
        'phase10_inventory_traceability',
        'phase10_accounting_integrity',
      ]));
      expect(summary.counts['phase10HealthyChecks'], isA<int>());

      final after = <String, int>{
        for (final table in before.keys) table: await _count(fixture, table),
      };
      expect(after, before);
    },
  );
}
