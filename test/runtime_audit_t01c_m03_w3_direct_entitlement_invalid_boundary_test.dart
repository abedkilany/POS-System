import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 Direct entitlement check with blank API base returns unknown locally',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final beforeRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values ORDER BY key',
      ).get();

      final allowed = await DirectControlPlaneService(fixture.store)
          .checkDirectSyncPlanAccess(
        const VpsControlPlaneSettings(enabled: true, apiBaseUrl: '  '),
      );

      final afterRows = await fixture.database.customSelect(
        'SELECT key, value FROM local_key_values ORDER BY key',
      ).get();
      expect(allowed, isNull);
      expect(
        afterRows.map((row) => row.data).toList(),
        beforeRows.map((row) => row.data).toList(),
      );
    },
  );
}
