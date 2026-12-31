import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-008 overlapping factory resets leave a coherent empty device',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-factory-reset-concurrent-product',
        name: 'Concurrent reset product',
        code: 'M03-RESET-CONCURRENT',
        price: 10,
        cost: 4,
        stock: 1,
        category: 'M03',
      ),
    );

    await Future.wait(<Future<void>>[
      fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false),
      fixture.store.recovery.factoryResetLocalDevice(enforcePermission: false),
    ]);

    expect(fixture.store.catalog.products, isEmpty);
    expect(fixture.store.sync.changes, isEmpty);
    expect(fixture.store.sync.queue, isEmpty);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.standalone);
    final productsRow = await fixture.database.customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable.withString('products_v4'),
      ],
    ).getSingle();
    expect(jsonDecode(productsRow.read<String>('value')), isEmpty);
    final durableQueue = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM sync_queue',
    ).getSingle();
    final durableEvents = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM sync_events',
    ).getSingle();
    expect(durableQueue.read<int>('count'), 0);
    expect(durableEvents.read<int>('count'), 0);
    final persisted = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'app_identity_v1'",
    ).getSingle();
    final persistedIdentity =
        jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
    expect(
      persistedIdentity['deviceId'],
      fixture.store.runtime.identity.deviceId,
    );
    expect(persistedIdentity['deviceRole'], 'standalone');
  });
}
