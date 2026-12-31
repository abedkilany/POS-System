import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping local factory resets settle on one empty standalone store',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-reset-concurrency-product',
        code: 'M03-RESET-CONCURRENCY',
        name: 'Reset concurrency preimage',
        price: 15,
        cost: 7,
        stock: 0,
        category: 'M03 reset concurrency',
      ),
    );

    final results = await Future.wait(<Future<void>>[
      fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false),
      fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false),
    ]);

    expect(results, hasLength(2));
    expect(fixture.store.catalog.products, isEmpty);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
    expect(fixture.store.sync.queue, isEmpty);
    final identityRow = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'app_identity_v1'",
    ).getSingle();
    final persistedIdentity = jsonDecode(identityRow.read<String>('value'))
        as Map<String, dynamic>;
    expect(persistedIdentity['deviceId'], fixture.store.runtime.identity.deviceId);
    expect(persistedIdentity['deviceRole'], 'standalone');
    final productRow = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    expect(jsonDecode(productRow.read<String>('value')), isEmpty);
  });
}
