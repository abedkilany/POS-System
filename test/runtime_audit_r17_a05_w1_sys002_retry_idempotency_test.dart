import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _selectedRetryProduct(String name) => Product(
      id: 'r17-a05-sys002-retry-product',
      code: 'R17-A05-SYS002-RETRY',
      name: name,
      price: 47,
      cost: 28,
      stock: 0,
      category: 'R17 selected retry witness',
    );

Future<void> _authorizeSelectedRestore(M03Fixture fixture) async {
  expect(
    await fixture.store.security.authorizeSensitiveAction(
      action: SensitiveAction.backupRestore,
      password: M03Fixture.ownerPassword,
    ),
    isTrue,
  );
}

Future<List<Map<String, dynamic>>> _tableRows(
  M03Fixture fixture,
  String table,
) async {
  final rows = await fixture.database
      .customSelect('SELECT * FROM $table ORDER BY rowid')
      .get();
  return rows.map((row) => Map<String, dynamic>.from(row.data)).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SYS-002.retry_idempotency: replaying identical selected-products restore records duplicate events but one product row',
    () async {
      final fixture = await M03Fixture.open();
      const productId = 'r17-a05-sys002-retry-product';
      const customerId = 'r17-a05-sys002-unselected-customer';
      await fixture.store.catalog.addOrUpdateProduct(
        _selectedRetryProduct('Backup selected product'),
      );
      final sameBackupJson = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        _selectedRetryProduct('Current product before retry'),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Unselected customer before retry',
          phone: '555-0202',
          address: 'Selected retry witness address',
        ),
      );
      const selectedSections = <String>{'products'};
      const inventoryTables = <String>[
        'warehouse_inventory',
        'inventory_batches',
        'inventory_batch_balances',
        'stock_operations',
        'stock_movements',
        'inventory_reconciliations',
        'inventory_migration_adjustments',
        'inventory_counts',
        'inventory_cost_layers',
      ];
      final inventoryBefore = <String, List<Map<String, dynamic>>>{
        for (final table in inventoryTables)
          table: await _tableRows(fixture, table),
      };
      final customerRowsBefore = await _tableRows(fixture, 'customers');

      // importBackupJson has no stable requestId parameter; each replay is a
      // separately authorized invocation of the same JSON and selected set.
      await _authorizeSelectedRestore(fixture);
      await fixture.store.recovery.importBackupJson(
        sameBackupJson,
        selectedSectionIds: selectedSections,
      );
      final firstReplayEventCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events "
        "WHERE entity_type = 'system' "
        "AND operation = 'restore_snapshot_ready'",
      ).getSingle();
      final firstReplayAuditCount = await fixture.database.customSelect(
        "SELECT COUNT(*) AS count FROM audit_logs "
        "WHERE entity_type = 'backup' AND action = 'restore_success'",
      ).getSingle();
      expect(firstReplayEventCount.read<int>('count'), 1);
      expect(firstReplayAuditCount.read<int>('count'), 1);
      await _authorizeSelectedRestore(fixture);
      await fixture.store.recovery.importBackupJson(
        sameBackupJson,
        selectedSectionIds: selectedSections,
      );

      expect(
        fixture.store.catalog.productById(productId)?.name,
        'Backup selected product',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(durableProducts.where((product) => product.id == productId),
          hasLength(1));
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Backup selected product',
      );
      final durableCustomerAfter = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(await _tableRows(fixture, 'customers'), customerRowsBefore);
      expect(
        durableCustomerAfter.singleWhere((customer) => customer.id == customerId).name,
        'Unselected customer before retry',
      );
      for (final table in inventoryTables) {
        expect(await _tableRows(fixture, table), inventoryBefore[table],
            reason: 'selected products replay must not change $table');
      }

      final productSetting = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle();
      final serializedProducts =
          jsonDecode(productSetting.read<String>('value')) as List<dynamic>;
      expect(
        serializedProducts.where((product) =>
            (product as Map<String, dynamic>)['id'] == productId),
        hasLength(1),
      );
      final restoreEvents = await fixture.database.customSelect(
        "SELECT id, payload_json, sequence FROM sync_events "
        "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready' "
        'ORDER BY sequence ASC',
      ).get();
      expect(restoreEvents, hasLength(2));
      final commandIds = restoreEvents.map((row) {
        final payload = jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>;
        return payload['commandId'] as String;
      }).toSet();
      final generations = restoreEvents.map((row) {
        final payload = jsonDecode(row.read<String>('payload_json'))
            as Map<String, dynamic>;
        return payload['snapshotGeneration'] as String;
      }).toSet();
      expect(commandIds, hasLength(2));
      expect(generations, hasLength(2));
      final restoreAudits = await fixture.database.customSelect(
        "SELECT id FROM audit_logs WHERE entity_type = 'backup' "
        "AND action = 'restore_success'",
      ).get();
      expect(restoreAudits, hasLength(2));
    },
  );
}
