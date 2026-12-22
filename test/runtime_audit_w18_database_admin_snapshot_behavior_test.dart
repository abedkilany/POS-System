import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/database_sql_editor_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('database admin snapshot reads typed rows and schema after reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp('t01c_w18_admin_snapshot_');
    final file = File('${directory.path}/isolated.sqlite');
    const customerId = 'w18-admin-fixture-customer';
    const customerName = 'Isolated Customer';
    const timestamp = '2025-01-02T03:04:05.000Z';
    final customer = <String, Object?>{
      'id': customerId,
      'name': customerName,
      'phone': '5550102',
      'address': 'Temporary test address',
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
        Map<String, dynamic>.from(customer),
        sortIndex: 0,
      );
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      var adminEntries = await LocalDatabaseService.adminEntries();
      final firstRows = jsonDecode(adminEntries[BusinessSqliteStore.customersKey]!)
          as List<dynamic>;
      expect(firstRows, hasLength(1));
      expect((firstRows.single as Map<String, dynamic>)['id'], customerId);
      expect((firstRows.single as Map<String, dynamic>)['name'], customerName);

      final columns = await db.customSelect(
        'PRAGMA table_info(customers)',
      ).get();
      final columnNames = columns
          .map((row) => row.data['name']?.toString())
          .toSet();
      expect(columnNames, containsAll(<String>['id', 'name', 'phone', 'address']));

      await LocalDatabaseService.resetForTesting();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      adminEntries = await LocalDatabaseService.adminEntries();
      final reopenedRows = jsonDecode(
        adminEntries[BusinessSqliteStore.customersKey]!,
      ) as List<dynamic>;
      expect(reopenedRows, hasLength(1));
      expect((reopenedRows.single as Map<String, dynamic>)['id'], customerId);
      expect((reopenedRows.single as Map<String, dynamic>)['name'], customerName);

      final queryView = await DatabaseSqlEditorService.runScript(
        "SELECT id, name FROM customers WHERE id = '$customerId'",
        allowWrites: false,
      );
      expect(queryView.single.rows, <Map<String, Object?>>[
        <String, Object?>{'id': customerId, 'name': customerName},
      ]);
      final integrity = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.data.values.single, 'ok');
    } finally {
      await LocalDatabaseService.resetForTesting();
      await directory.delete(recursive: true);
    }
  });
}
