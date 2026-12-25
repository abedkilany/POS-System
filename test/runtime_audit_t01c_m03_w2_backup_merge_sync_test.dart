import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('SYS-003 merging Host backup marks its change synced on the Client',
      () async {
    var fixture = await M03Fixture.open(role: DeviceRole.host);
    addTearDown(() => fixture.close());
    const productId = 'm03-backup-merge-sync-product';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'M03 Host backup product',
        code: 'M03-BACKUP-SYNC',
        price: 16,
        cost: 7,
        stock: 2,
        category: 'M03',
      ),
    );
    final hostChange = fixture.store.sync.pendingChanges
        .singleWhere((change) => change.entityId == productId);
    await fixture.store.sync.markAllChangesSynced();
    final hostBackup = await fixture.store.recovery.exportBackupJson();
    await fixture.close();

    fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.directConnected,
    );
    final clientDeviceId = fixture.store.runtime.identity.deviceId;
    await fixture.store.recovery.mergeBackupJson(hostBackup);

    expect(
      fixture.store.catalog.allProductsForDiagnostics
          .singleWhere((product) => product.id == productId)
          .name,
      'M03 Host backup product',
    );
    final mergedChange = fixture.store.sync.changes
        .singleWhere((change) => change.id == hostChange.id);
    expect(mergedChange.isSynced, isTrue);
    expect(
      fixture.store.sync.pendingChanges.map((change) => change.id),
      isNot(contains(hostChange.id)),
    );
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.deviceId, clientDeviceId);
  });
}
