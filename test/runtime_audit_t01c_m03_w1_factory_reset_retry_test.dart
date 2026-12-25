import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('replaying local factory reset keeps data empty but rotates identity again',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-reset-retry-product',
        code: 'M03-RESET-RETRY',
        name: 'Reset retry preimage',
        price: 15,
        cost: 7,
        stock: 0,
        category: 'M03 reset retry',
      ),
    );
    final beforeDeviceId = fixture.store.runtime.identity.deviceId;

    await fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false);
    final firstResetDeviceId = fixture.store.runtime.identity.deviceId;
    await fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false);
    final secondResetDeviceId = fixture.store.runtime.identity.deviceId;

    expect(firstResetDeviceId, isNot(beforeDeviceId));
    expect(secondResetDeviceId, isNot(firstResetDeviceId));
    expect(fixture.store.catalog.products, isEmpty);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
    expect(fixture.store.sync.queue, isEmpty);
  });
}
