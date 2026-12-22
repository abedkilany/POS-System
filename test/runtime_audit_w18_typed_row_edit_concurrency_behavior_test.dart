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

  test('concurrent typed row edits leave one complete committed version',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_edit_concurrent_');
    final file = File('${directory.path}/isolated.sqlite');
    const id = 'w18-concurrent-edit-customer';
    const timestamp = '2025-07-08T09:10:11.000Z';
    Map<String, Object?> customer(String name, String address) =>
        <String, Object?>{
          'id': id,
          'name': name,
          'phone': '5550708',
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
    String payload(String name, String address) =>
        jsonEncode(<Map<String, Object?>>[customer(name, address)]);

    await LocalDatabaseService.resetForTesting();
    try {
      final db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await BusinessSqliteStore.upsertEntityPayload(
        db,
        BusinessSqliteStore.customersKey,
        Map<String, dynamic>.from(customer('Initial Name', 'Initial Address')),
        sortIndex: 0,
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      await Future.wait<void>(<Future<void>>[
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          payload('Concurrent Name A', 'Concurrent Address A'),
        ),
        LocalDatabaseService.setString(
          BusinessSqliteStore.customersKey,
          payload('Concurrent Name B', 'Concurrent Address B'),
        ),
      ]);

      final rows = await db.customSelect(
        'SELECT id, name, address FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(id)],
      ).get();
      expect(rows, hasLength(1));
      final finalPair = <String>[
        rows.single.data['name'] as String,
        rows.single.data['address'] as String,
      ];
      expect(
        <List<String>>[
          <String>['Concurrent Name A', 'Concurrent Address A'],
          <String>['Concurrent Name B', 'Concurrent Address B'],
        ],
        contains(finalPair),
      );
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
