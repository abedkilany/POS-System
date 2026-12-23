import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('malformed delete-list payload is rejected and keeps rows active',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_delete_boundary_');
    final file = File('${directory.path}/isolated.sqlite');
    const ids = <String>['w18-boundary-customer-a', 'w18-boundary-customer-b'];
    const timestamp = '2025-04-05T06:07:08.000Z';
    Map<String, dynamic> customer(String id) => <String, dynamic>{
          'id': id,
          'name': 'Customer $id',
          'phone': '5550405',
          'address': 'Boundary fixture',
          'createdAt': timestamp,
          'updatedAt': timestamp,
          'deletedAt': null,
          'deviceId': 'fixture-device',
          'syncStatus': 'synced',
          'storeId': 'fixture-store',
          'branchId': 'fixture-branch',
          'version': 1,
          'lastModifiedByDeviceId': 'fixture-device',
        };

    await LocalDatabaseService.resetForTesting();
    try {
      final db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await BusinessSqliteStore.upsertEntityPayloads(
        db,
        BusinessSqliteStore.customersKey,
        ids.map(customer).toList(growable: false),
        sortIndices: <int>[0, 1],
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      await expectLater(
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          '{malformed-json',
        ),
        throwsFormatException,
      );
      await expectLater(
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          '{"id":"not-a-row-list"}',
        ),
        throwsFormatException,
      );

      final active = await BusinessSqliteStore.queryCustomers(db, limit: 10);
      expect(active.items.map((item) => item.id).toSet(), ids.toSet());
      final admin = await LocalDatabaseService.adminEntries();
      final adminRows = admin[BusinessSqliteStore.customersKey];
      expect(adminRows, isNotNull);
      final persisted = await db.customSelect(
        "SELECT COUNT(*) AS total, SUM(CASE WHEN deleted_at = '' THEN 1 ELSE 0 END) AS active FROM customers",
      ).getSingle();
      expect(persisted.data['total'], 2);
      expect(persisted.data['active'], 2);
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
