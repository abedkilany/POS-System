import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('typed row edits roll back on write failure and repeat idempotently',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_row_edit_');
    final file = File('${directory.path}/isolated.sqlite');
    const customerId = 'w18-edit-fixture-customer';
    const timestamp = '2025-02-03T04:05:06.000Z';
    Map<String, Object?> customer(String name, String address) =>
        <String, Object?>{
          'id': customerId,
          'name': name,
          'phone': '5550203',
          'address': address,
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
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await BusinessSqliteStore.upsertEntityPayload(
        db,
        BusinessSqliteStore.customersKey,
        customer('Original Customer', 'Original address'),
        sortIndex: 0,
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      await db.customStatement('''
        CREATE TRIGGER reject_w18_customer_edit
        BEFORE INSERT ON customers
        WHEN NEW.id = '$customerId' AND NEW.name = 'Rejected Customer'
        BEGIN
          SELECT RAISE(ABORT, 'isolated customer edit rejection');
        END
      ''');

      await expectLater(
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          jsonEncode(<Map<String, Object?>>[
            customer('Rejected Customer', 'Must not commit'),
          ]),
        ),
        throwsA(anything),
      );
      var persisted = await db.customSelect(
        'SELECT name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).getSingle();
      expect(persisted.data['name'], 'Original Customer');
      expect(persisted.data['address'], 'Original address');

      await db.customStatement('DROP TRIGGER reject_w18_customer_edit');
      final updatedPayload = customer('Updated Customer', 'Updated address');
      final updatedList = jsonEncode(<Map<String, Object?>>[updatedPayload]);
      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        updatedList,
      );
      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        updatedList,
      );
      persisted = await db.customSelect(
        'SELECT name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).getSingle();
      expect(persisted.data['name'], 'Updated Customer');
      expect(persisted.data['address'], 'Updated address');

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final admin = await LocalDatabaseService.adminEntries();
      final rows = jsonDecode(admin[BusinessSqliteStore.customersKey]!) as List<dynamic>;
      expect(rows, hasLength(1));
      expect((rows.single as Map<String, dynamic>)['name'], 'Updated Customer');
      expect((rows.single as Map<String, dynamic>)['address'], 'Updated address');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
