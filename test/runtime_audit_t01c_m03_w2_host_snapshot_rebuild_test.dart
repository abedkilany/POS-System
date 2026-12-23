import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _LocalSnapshotLanService extends LanSyncService {
  _LocalSnapshotLanService(super.store, this.snapshotJson);

  final String snapshotJson;
  int rebuildCalls = 0;

  @override
  Future<LanSyncResult> repairFromHostSnapshot(
    String host, {
    int port = 8787,
    String token = '',
    LanSyncProgressCallback? onProgress,
  }) async {
    rebuildCalls += 1;
    expect(host, 'm03-local-host');
    expect(port, 8787);
    expect(token, 'm03-fixture-token');
    await store.sync.importSnapshotJson(snapshotJson);
    return const LanSyncResult(ok: true, message: 'local fixture snapshot applied');
  }
}

Product _product(String name, {required double price}) => Product(
      id: 'm03-host-snapshot-product',
      code: 'M03-HOST-COFFEE',
      name: name,
      price: price,
      cost: 5,
      stock: 4,
      category: 'M03 host snapshot',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LAN client rebuild applies the controlled host snapshot to SQLite',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    await fixture.store.catalog.addOrUpdateProduct(
      _product('Client preimage', price: 8),
    );
    final hostSnapshot = jsonEncode({
      'products': [_product('Host snapshot coffee', price: 19).toJson()],
      'customers': [],
    });
    final service = _LocalSnapshotLanService(fixture.store, hostSnapshot);
    final adapter = LanSyncTransportAdapter(
      service: service,
      settings: const LanSyncSettings(
        host: 'm03-local-host',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-fixture-token',
      ),
    );

    final result = await adapter.rebuildFromHostSnapshot();
    final row = await fixture.database.customSelect('''
      SELECT id, code, name, price FROM products
       WHERE id = 'm03-host-snapshot-product'
    ''').getSingle();

    expect(service.rebuildCalls, 1);
    expect(result.ok, isTrue);
    expect(row.data, {
      'id': 'm03-host-snapshot-product',
      'code': 'M03-HOST-COFFEE',
      'name': 'Host snapshot coffee',
      'price': 19.0,
    });
    expect(
      fixture.store.catalog.products
          .singleWhere((product) => product.id == 'm03-host-snapshot-product')
          .name,
      'Host snapshot coffee',
    );
  });
}
