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

  test('typed row delete is idempotent, recoverable and durable', () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_row_delete_');
    final file = File('${directory.path}/isolated.sqlite');
    const retainedId = 'w18-delete-retained-customer';
    const deletedId = 'w18-delete-recoverable-customer';
    const timestamp = '2025-03-04T05:06:07.000Z';
    Map<String, Object?> customer(String id, String name, {String? deletedAt}) =>
        <String, Object?>{
          'id': id,
          'name': name,
          'phone': '5550304',
          'address': 'Isolated test address',
          'createdAt': timestamp,
          'updatedAt': timestamp,
          'deletedAt': deletedAt,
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
      await BusinessSqliteStore.upsertEntityPayloads(
        db,
        BusinessSqliteStore.customersKey,
        <Map<String, dynamic>>[
          Map<String, dynamic>.from(customer(retainedId, 'Retained Customer')),
          Map<String, dynamic>.from(customer(deletedId, 'Recoverable Customer')),
        ],
        sortIndices: <int>[0, 1],
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      final retained = customer(retainedId, 'Retained Customer');
      final deleteSelection = jsonEncode(<Map<String, Object?>>[retained]);
      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        deleteSelection,
      );
      final afterDelete = await db.customSelect(
        'SELECT deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deletedId)],
      ).getSingle();
      final deletedAtAfterFirstWrite = afterDelete.data['deleted_at']?.toString();
      expect(deletedAtAfterFirstWrite, isNotEmpty);

      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        deleteSelection,
      );
      final afterRetry = await db.customSelect(
        'SELECT deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deletedId)],
      ).getSingle();
      expect(afterRetry.data['deleted_at'], deletedAtAfterFirstWrite);
      final activeAfterDelete = await BusinessSqliteStore.queryCustomers(
        db,
        limit: 10,
      );
      expect(activeAfterDelete.items.map((item) => item.id).toList(), <String>[retainedId]);

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final adminAfterReopen = await LocalDatabaseService.adminEntries();
      final rowsAfterReopen = jsonDecode(
        adminAfterReopen[BusinessSqliteStore.customersKey]!,
      ) as List<dynamic>;
      expect(rowsAfterReopen, hasLength(2));
      expect(
        (rowsAfterReopen.singleWhere((row) =>
                    (row as Map<String, dynamic>)['id'] == deletedId)
                as Map<String, dynamic>)['deletedAt'],
        isNotNull,
      );
      final activeAfterReopen = await BusinessSqliteStore.queryCustomers(
        db,
        limit: 10,
      );
      expect(
        activeAfterReopen.items.map((item) => item.id).toList(),
        <String>[retainedId],
      );
      final deletedSqlAfterReopen = await db.customSelect(
        'SELECT deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deletedId)],
      ).getSingle();
      expect(deletedSqlAfterReopen.data['deleted_at'], isNotEmpty);

      await LocalDatabaseService.setString(
        BusinessSqliteStore.customersKey,
        jsonEncode(<Map<String, Object?>>[
          retained,
          customer(deletedId, 'Recoverable Customer'),
        ]),
      );
      final activeAfterRestore = await BusinessSqliteStore.queryCustomers(
        db,
        limit: 10,
      );
      expect(
        activeAfterRestore.items.map((item) => item.id).toSet(),
        <String>{retainedId, deletedId},
      );
      final restoredRow = await db.customSelect(
        'SELECT deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deletedId)],
      ).getSingle();
      expect(restoredRow.data['deleted_at'], '');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
