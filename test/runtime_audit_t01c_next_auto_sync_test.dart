import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_r17_a04_w1_aux025_cross_module_test.dart' as crossModule;
import 'runtime_audit_r17_a04_w1_aux025_direct_controller_sync_test.dart'
    as directPeer;
import 'runtime_audit_r17_a04_w1_aux025_invalid_boundary_test.dart'
    as invalidBoundary;
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  crossModule.main();
  directPeer.main();
  invalidBoundary.main();

  test('AUX-011 denied syncManage blocks both automatic child routes', () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    final user = fixture.store.security.activeUser!;
    await fixture.store.security.applySessionUser(
      activeUser: user,
      currentRole: 'restricted',
      permissions: <String>{},
      rememberLogin: false,
    );

    var lanCalls = 0;
    var directCalls = 0;
    final lan = UnifiedAutoLanSyncController(
      fixture.store,
      syncRunner: (settings, progress) async {
        lanCalls += 1;
        return const UnifiedSyncResult(ok: true, message: 'unexpected');
      },
    );
    final direct = UnifiedAutoDirectSyncController(
      fixture.store,
      syncRunner: () async {
        directCalls += 1;
        return const UnifiedSyncResult(ok: true, message: 'unexpected');
      },
    );

    await lan.runClientSync();
    await direct.tick();

    expect(lanCalls, 0);
    expect(directCalls, 0);
  });
}
