import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _HostSnapshotRead {
  const _HostSnapshotRead(this.manifest, this.payload);

  final Map<String, dynamic> manifest;
  final Map<String, dynamic> payload;
}

Future<_HostSnapshotRead> _readHostSnapshot(
  M03Fixture fixture,
  DirectHostSyncEndpoint endpoint,
) async {
  final manifest = await endpoint.handleRequest(
    'direct_client_snapshot_manifest',
    const <String, dynamic>{},
  );
  final chunkCount = (manifest['totalChunks'] as num).toInt();
  final chunks = <Map<String, dynamic>>[];
  for (var index = 0; index < chunkCount; index++) {
    final response = await endpoint.handleRequest(
      'direct_client_snapshot_chunk',
      <String, dynamic>{'index': index},
    );
    chunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
  }
  return _HostSnapshotRead(
    Map<String, dynamic>.from(manifest),
    fixture.store.sync.snapshotPayloadFromChunks(chunks),
  );
}

Product _product(String name) => Product(
      id: 'r17-a05-aux070-restored-product',
      code: 'R17-A05-AUX070',
      name: name,
      price: 19,
      cost: 11,
      stock: 0,
      category: 'R17 restore witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.cross_module: selected product restore updates SQLite while an existing Direct peer snapshot stays stale',
    () async {
      final fixture = await M03Fixture.open();
      const customerId = 'r17-a05-aux070-unselected-customer';
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-aux070-actor',
          fullName: 'R17 AUX-070 actor',
          username: 'r17-a05-w1-aux070-actor',
          passwordHash: '',
          roleId: 'r17-a05-w1-aux070-role',
        ),
        currentRole: 'r17-a05-w1-aux070-role',
        permissions: {
          AppPermission.backupExport,
          AppPermission.backupRestore,
          AppPermission.productsManage,
          AppPermission.customersManage,
        },
        rememberLogin: false,
      );

      await fixture.store.catalog.addOrUpdateProduct(_product('Archived value'));
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(_product('Live value'));
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected live customer',
          phone: '555-0170',
          address: 'Live address',
        ),
      );

      final existingPeer = DirectHostSyncEndpoint(fixture.store);
      final beforeImport = await _readHostSnapshot(fixture, existingPeer);
      expect(
        ((beforeImport.payload['products'] as List<dynamic>).single as Map)['name'],
        'Live value',
      );

      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );

      expect(
        fixture.store.catalog.productById('r17-a05-aux070-restored-product')?.name,
        'Archived value',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(
        durableProducts
            .singleWhere((product) =>
                product.id == 'r17-a05-aux070-restored-product')
            .name,
        'Archived value',
      );
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        durableCustomers.singleWhere((customer) => customer.id == customerId).name,
        'Unselected live customer',
      );

      final stalePeerSnapshot = await _readHostSnapshot(fixture, existingPeer);
      expect(stalePeerSnapshot.manifest['jobId'], beforeImport.manifest['jobId']);
      expect(
        ((stalePeerSnapshot.payload['products'] as List<dynamic>).single as Map)['name'],
        'Live value',
      );
      final newlyConnectedPeerSnapshot = await _readHostSnapshot(
        fixture,
        DirectHostSyncEndpoint(fixture.store),
      );
      expect(
        ((newlyConnectedPeerSnapshot.payload['products'] as List<dynamic>).single as Map)['name'],
        'Archived value',
      );
      expect(
        ((newlyConnectedPeerSnapshot.payload['customers'] as List<dynamic>)
                .singleWhere((customer) => (customer as Map)['id'] == customerId)
            as Map)['name'],
        'Unselected live customer',
      );
    },
  );
}
