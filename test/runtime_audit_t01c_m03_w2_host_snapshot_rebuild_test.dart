import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/lan_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/core/services/lan_sync_service.dart';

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
    try {
      await store.sync.importSnapshotJson(snapshotJson);
      return const LanSyncResult(
        ok: true,
        message: 'local fixture snapshot applied',
      );
    } catch (error) {
      return LanSyncResult(
        ok: false,
        message: 'local fixture snapshot rejected: $error',
      );
    }
  }
}

Product _product(String name, {required double price}) => Product(
      id: 'm03-host-snapshot-product',
      code: 'M03-HOST-COFFEE',
      name: name,
      price: price,
      cost: 5,
      stock: 0,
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
    final before = await fixture.database.customSelect(
      "SELECT name, price FROM products WHERE id = 'm03-host-snapshot-product'",
    ).getSingle();
    expect(before.data, {'name': 'Client preimage', 'price': 8.0});
    final clientIdentity = fixture.store.runtime.identity;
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
    expect(fixture.store.runtime.identity.deviceId, clientIdentity.deviceId);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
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

  test('LAN client rejects malformed host snapshot without changing SQLite',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    await fixture.store.catalog.addOrUpdateProduct(
      _product('Client preimage', price: 8),
    );
    final service = _LocalSnapshotLanService(fixture.store, '{malformed');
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
    expect(result.ok, isFalse);
    expect(result.message, contains('snapshot rejected'));
    expect(result.message, contains('FormatException'));
    expect(row.data, {
      'id': 'm03-host-snapshot-product',
      'code': 'M03-HOST-COFFEE',
      'name': 'Client preimage',
      'price': 8.0,
    });
    expect(
      fixture.store.catalog.products
          .singleWhere((product) => product.id == 'm03-host-snapshot-product')
          .name,
      'Client preimage',
    );
  });

  test('LAN snapshot row failure rolls back earlier business rows', () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      _product('Client preimage before row failure', price: 8),
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w2_fail_customer_snapshot_insert
      BEFORE INSERT ON settings
      WHEN NEW.key = 'customers_v4'
      BEGIN
        SELECT RAISE(ABORT, 'M03 injected customer snapshot failure');
      END;
    ''');
    final snapshot = jsonEncode({
      'products': [
        _product('Host replacement before failure', price: 19).toJson(),
      ],
      'customers': [
        {'id': 'm03-snapshot-customer', 'name': 'Injected customer'}
      ],
    });
    final service = _LocalSnapshotLanService(fixture.store, snapshot);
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
      SELECT name, price FROM products
       WHERE id = 'm03-host-snapshot-product'
    ''').getSingle();

    expect(service.rebuildCalls, 1);
    expect(result.ok, isFalse);
    expect(result.message, contains('M03 injected customer snapshot failure'));
    expect(row.data, {
      'name': 'Client preimage before row failure',
      'price': 8.0,
    });
  });

  test('replaying the same LAN host snapshot keeps one identical product row',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.client);
    final hostSnapshot = jsonEncode({
      'products': [_product('Replay host coffee', price: 21).toJson()],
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

    final firstResult = await adapter.rebuildFromHostSnapshot();
    final firstRows = await fixture.database.customSelect('''
      SELECT id, code, name, price FROM products
       WHERE id = 'm03-host-snapshot-product'
    ''').get();
    final retryResult = await adapter.rebuildFromHostSnapshot();
    final retryRows = await fixture.database.customSelect('''
      SELECT id, code, name, price FROM products
       WHERE id = 'm03-host-snapshot-product'
    ''').get();

    expect(firstResult.ok, isTrue);
    expect(retryResult.ok, isTrue);
    expect(service.rebuildCalls, 2);
    expect(firstRows, hasLength(1));
    expect(retryRows, hasLength(1));
    expect(retryRows.single.data, firstRows.single.data);
    expect(retryRows.single.data, {
      'id': 'm03-host-snapshot-product',
      'code': 'M03-HOST-COFFEE',
      'name': 'Replay host coffee',
      'price': 21.0,
    });
  });

  test('LAN Host rebuild is rejected before contacting a snapshot endpoint',
      () async {
    final fixture = await M03Fixture.open(role: DeviceRole.host);
    final service = LanSyncService(fixture.store);
    final adapter = LanSyncTransportAdapter(
      service: service,
      settings: const LanSyncSettings(
        host: 'm03-unreachable-fixture-host',
        port: 8787,
        autoSyncEnabled: true,
        hostModeEnabled: true,
        setupComplete: true,
        mode: LanSyncDeviceMode.host,
        secret: 'm03-fixture-token',
      ),
    );
    final progress = <String>[];

    final result = await adapter.rebuildFromHostSnapshot(
      onProgress: (_, label) => progress.add(label),
    );

    expect(result.ok, isFalse);
    expect(result.message,
        'Host devices cannot rebuild from LAN Host snapshots. Use Transfer Host instead.');
    expect(progress, isEmpty);
  });

  test('client host snapshot rebuild survives reopening the same SQLite file',
      () async {
    final directory = await Directory.systemTemp.createTemp('m03-rebuild-restart-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/client.sqlite');
    final fixture = await M03Fixture.open(file: file, role: DeviceRole.client);
    final clientId = fixture.store.runtime.identity.deviceId;
    final hostSnapshot = jsonEncode({
      'products': [_product('Restarted host coffee', price: 23).toJson()],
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
    final beforeRestart = await fixture.database.customSelect('''
          SELECT id, code, name, price FROM products
           WHERE id = 'm03-host-snapshot-product'
        ''').getSingle();
    expect(result.ok, isTrue);
    expect(beforeRestart.read<String>('name'), 'Restarted host coffee');
    await fixture.close();

    final reopened = await M03Fixture.open(file: file, role: DeviceRole.client);
    final reopenedRow = await reopened.database.customSelect('''
          SELECT id, code, name, price FROM products
           WHERE id = 'm03-host-snapshot-product'
        ''').getSingle();
    expect(reopened.store.runtime.identity.deviceId, clientId);
    expect(reopened.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(reopenedRow.data, beforeRestart.data);
    expect(
      reopened.store.catalog.products
          .singleWhere((product) => product.id == 'm03-host-snapshot-product')
          .name,
      'Restarted host coffee',
    );
  });
}
