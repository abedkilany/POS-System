import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'supplier replay with stable ID keeps one supplier and records update',
    () async {
      const supplierId = 'm01-w1-supplier-replay';
      final intent = Supplier(
        id: supplierId,
        name: 'W1 Stable Supplier',
        phone: '555-8100',
        address: '81 W1 Supplier Road',
        notes: 'Stable identity replay',
      );
      await store.commerce.addOrUpdateSupplier(intent);
      await store.commerce.addOrUpdateSupplier(intent);

      final supplierRows = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, name, phone FROM suppliers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(supplierId)],
      ).get();
      expect(supplierRows, hasLength(1));
      expect(supplierRows.single.read<String>('id'), supplierId);
      expect(supplierRows.single.read<String>('name'), 'W1 Stable Supplier');
      expect(supplierRows.single.read<String>('phone'), '555-8100');

      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events "
        "WHERE entity_type = 'supplier' AND entity_id = ? ORDER BY sequence",
        variables: <Variable<Object>>[Variable<String>(supplierId)],
      ).get();
      expect(events.map((row) => row.read<String>('operation')).toList(),
          <String>['create', 'update']);
    },
  );
}
