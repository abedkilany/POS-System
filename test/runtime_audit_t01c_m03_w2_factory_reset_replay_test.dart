import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-008 replayed factory reset rotates the cleared device identity',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(fixture.close);
    final initialDeviceId = fixture.store.runtime.identity.deviceId;
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-factory-reset-replay-first',
        name: 'First reset product',
        code: 'M03-RESET-REPLAY-1',
        price: 10,
        cost: 4,
        stock: 1,
        category: 'M03',
      ),
    );
    await fixture.store.recovery.factoryResetLocalDevice(
      enforcePermission: false,
    );
    final firstResetDeviceId = fixture.store.runtime.identity.deviceId;
    expect(firstResetDeviceId, isNot(initialDeviceId));
    expect(fixture.store.catalog.products, isEmpty);
    final firstProducts = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('products_v4'),
      ],
    ).getSingle();
    expect(jsonDecode(firstProducts.read<String>('value')), isEmpty);
    final firstIdentity = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('app_identity_v1'),
      ],
    ).getSingle();
    expect(
      (jsonDecode(firstIdentity.read<String>('value'))
          as Map<String, dynamic>)['deviceId'],
      firstResetDeviceId,
    );

    await fixture.store.recovery.factoryResetLocalDevice(
      enforcePermission: false,
    );
    final replayDeviceId = fixture.store.runtime.identity.deviceId;
    expect(replayDeviceId, isNot(firstResetDeviceId));
    expect(fixture.store.catalog.products, isEmpty);
    final persisted = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'app_identity_v1'",
    ).getSingle();
    final persistedIdentity =
        jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
    expect(persistedIdentity['deviceId'], replayDeviceId);
    expect(persistedIdentity['deviceRole'], 'standalone');
    final replayProducts = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('products_v4'),
      ],
    ).getSingle();
    expect(jsonDecode(replayProducts.read<String>('value')), isEmpty);
    final resetAudit = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM audit_logs WHERE action = ?',
      variables: const <Variable<Object>>[
        Variable.withString('factory_reset_started'),
      ],
    ).getSingle();
    expect(resetAudit.read<int>('count'), 2);
  });
}
