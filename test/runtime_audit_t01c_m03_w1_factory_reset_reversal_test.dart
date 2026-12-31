import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<void> _authorize(
  M03Fixture fixture,
  String action,
) async {
  expect(
    await fixture.store.security.authorizeSensitiveAction(
      action: action,
      password: M03Fixture.ownerPassword,
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('authorized backup restore compensates factory reset business loss',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const productId = 'm03-w1-reset-reversal-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        code: 'M03-RESET-REVERSAL',
        name: 'Recoverable reset preimage',
        price: 21,
        cost: 8,
        stock: 0,
        category: 'M03 reset reversal',
      ),
    );
    final backup = await fixture.store.recovery.exportBackupJson();
    final previousDeviceId = fixture.store.runtime.identity.deviceId;

    await _authorize(fixture, SensitiveAction.databaseDestructive);
    await fixture.store.recovery.factoryResetLocalDevice();
    final resetDeviceId = fixture.store.runtime.identity.deviceId;
    expect(resetDeviceId, isNot(previousDeviceId));
    expect(fixture.store.catalog.products, isEmpty);

    await _authorize(fixture, SensitiveAction.backupRestore);
    await fixture.store.recovery.importBackupJson(backup);

    expect(fixture.store.catalog.products, hasLength(1));
    expect(fixture.store.catalog.products.single.id, productId);
    expect(fixture.store.catalog.products.single.name, 'Recoverable reset preimage');
    expect(fixture.store.runtime.identity.deviceId, resetDeviceId);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
  });
}
