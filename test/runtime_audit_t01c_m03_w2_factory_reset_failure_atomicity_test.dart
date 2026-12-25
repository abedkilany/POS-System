import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('M03 factory reset failure exposes identity and product split', () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(fixture.close);
    const productId = 'm03-w2-reset-failure-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        code: 'M03-RESET-FAILURE',
        name: 'Persisted product preimage',
        price: 12,
        cost: 5,
        stock: 0,
        category: 'M03 reset failure',
      ),
    );
    final beforeDeviceId = fixture.store.runtime.identity.deviceId;
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w2_fail_factory_products_write
      BEFORE INSERT ON settings
      WHEN NEW.key = 'products_v4'
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected factory reset products failure');
      END;
    ''');

    await expectLater(
      fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false),
      throwsA(predicate<Object>(
        (error) => error
            .toString()
            .contains('M03 injected factory reset products failure'),
      )),
    );

    final productsRow = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final products = jsonDecode(productsRow.read<String>('value'))
        as List<dynamic>;
    final persistedIdentityRow = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'app_identity_v1'",
    ).getSingle();
    final persistedIdentity = jsonDecode(
      persistedIdentityRow.read<String>('value'),
    ) as Map<String, dynamic>;
    expect(products.single['id'], productId);
    expect(products.single['name'], 'Persisted product preimage');
    expect(fixture.store.runtime.identity.deviceId, isNot(beforeDeviceId));
    expect(persistedIdentity['deviceId'], isNot(beforeDeviceId));
    expect(fixture.store.catalog.products, isEmpty);
  });
}
