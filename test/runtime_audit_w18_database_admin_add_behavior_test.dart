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

  test('adding a typed row retries safely and rolls back a rejected batch',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_admin_add_');
    final file = File('${directory.path}/isolated.sqlite');
    const acceptedId = 'w18-add-accepted-customer';
    const rejectedId = 'w18-add-rejected-customer';
    const timestamp = '2025-06-07T08:09:10.000Z';
    Map<String, dynamic> customer(String id, String name) => <String, dynamic>{
          'id': id,
          'name': name,
          'phone': '5550607',
          'address': 'Add fixture address',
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
    String listPayload(List<Map<String, dynamic>> rows) => jsonEncode(rows);

    await LocalDatabaseService.resetForTesting();
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      final accepted = customer(acceptedId, 'Accepted Customer');
      final acceptedPayload = listPayload(<Map<String, dynamic>>[accepted]);
      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        acceptedPayload,
      );
      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        acceptedPayload,
      );
      var count = await db.customSelect(
        'SELECT COUNT(*) AS count FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(acceptedId)],
      ).getSingle();
      expect(count.data['count'], 1);

      await db.customStatement('''
        CREATE TRIGGER reject_w18_customer_add
        BEFORE INSERT ON customers
        WHEN NEW.id = '$rejectedId'
        BEGIN
          SELECT RAISE(ABORT, 'isolated customer add rejection');
        END
      ''');
      await expectLater(
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          listPayload(<Map<String, dynamic>>[
            customer(acceptedId, 'Must Roll Back'),
            customer(rejectedId, 'Rejected Customer'),
          ]),
        ),
        throwsA(anything),
      );
      final afterFailure = await db.customSelect(
        'SELECT id, name FROM customers ORDER BY id',
      ).get();
      expect(afterFailure.map((row) => row.data), <Map<String, Object?>>[
        <String, Object?>{'id': acceptedId, 'name': 'Accepted Customer'},
      ]);
      count = await db.customSelect(
        'SELECT COUNT(*) AS count FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(rejectedId)],
      ).getSingle();
      expect(count.data['count'], 0);

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final admin = await LocalDatabaseService.adminEntries();
      final rows = jsonDecode(admin[BusinessSqliteStore.customersKey]!) as List<dynamic>;
      expect(rows, hasLength(1));
      expect((rows.single as Map<String, dynamic>)['id'], acceptedId);
      expect((rows.single as Map<String, dynamic>)['name'], 'Accepted Customer');
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
