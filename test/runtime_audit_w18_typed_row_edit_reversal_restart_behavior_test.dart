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

  test('corrective row edit survives close and does not restore intermediate data',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_edit_reverse_');
    final file = File('${directory.path}/isolated.sqlite');
    const id = 'w18-reversal-customer';
    const timestamp = '2025-05-06T07:08:09.000Z';
    Map<String, Object?> customer(String name, String address) =>
        <String, Object?>{
          'id': id,
          'name': name,
          'phone': '5550506',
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
    Future<void> writeCustomer(Map<String, Object?> payload) =>
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          jsonEncode(<Map<String, Object?>>[payload]),
        );

    await LocalDatabaseService.resetForTesting();
    try {
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await BusinessSqliteStore.upsertEntityPayload(
        db,
        BusinessSqliteStore.customersKey,
        Map<String, dynamic>.from(customer('Original Name', 'Original Address')),
        sortIndex: 0,
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      await writeCustomer(customer('Temporary Name', 'Temporary Address'));
      var row = await db.customSelect(
        'SELECT name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      ).getSingle();
      expect(row.data['name'], 'Temporary Name');
      expect(row.data['address'], 'Temporary Address');

      await writeCustomer(customer('Original Name', 'Original Address'));
      row = await db.customSelect(
        'SELECT name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      ).getSingle();
      expect(row.data['name'], 'Original Name');
      expect(row.data['address'], 'Original Address');

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final reopened = await db.customSelect(
        'SELECT name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      ).getSingle();
      expect(reopened.data['name'], 'Original Name');
      expect(reopened.data['address'], 'Original Address');
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
