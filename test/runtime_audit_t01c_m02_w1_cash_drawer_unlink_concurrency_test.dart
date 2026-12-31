import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 concurrent drawer unlink requests converge on one assignment', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const deviceId = 'm02-w1-unlink-concurrent-device';
    const branchId = 'm02-w1-unlink-concurrent-branch';
    await AccountingService.createCashLocation(
      name: 'M02 W1 concurrent unlink drawer',
      type: 'cash_drawer',
      code: 'M02-W1-UNLINK-CONCURRENT',
    );
    final row = await db.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M02-W1-UNLINK-CONCURRENT' AND deleted_at = ''",
    ).getSingle();
    final drawerId = row.read<String>('id');
    await AccountingService.linkCashDrawerToDevice(
      cashLocationId: drawerId,
      deviceId: deviceId,
      branchId: branchId,
    );
    final linked = await db.customSelect(
      'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
      variables: [Variable<String>(drawerId)],
    ).getSingle();
    expect(linked.read<String>('device_id'), deviceId);
    expect(linked.read<String>('branch_id'), branchId);

    await Future.wait<void>([
      AccountingService.unlinkCashDrawerFromDevice(deviceId: deviceId),
      AccountingService.unlinkCashDrawerFromDevice(deviceId: deviceId),
    ]);

    final persisted = await db.customSelect(
      'SELECT device_id, branch_id FROM cash_locations WHERE id = ?',
      variables: [Variable<String>(drawerId)],
    ).getSingle();
    expect(persisted.read<String>('device_id'), isEmpty);
    expect(persisted.read<String>('branch_id'), branchId);
  });
}
