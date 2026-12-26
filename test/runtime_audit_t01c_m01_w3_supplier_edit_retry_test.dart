import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP002-RETRY-IDEMPOTENCY
  test('replaying the same supplier edit keeps one row with the requested state',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup002-edit-retry';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'Before retry',
        nameEn: 'Before retry',
        phone: '555-0203',
        address: 'Before address',
        notes: 'Initial record',
      ),
    );
    final current =
        store.commerce.suppliers.singleWhere((item) => item.id == supplierId);
    final editIntent = current.copyWith(
      name: 'After retry',
      nameEn: 'After retry',
      address: 'Persisted retry address',
      notes: 'Same stable supplier identity',
    );

    await store.commerce.addOrUpdateSupplier(editIntent);
    await store.commerce.addOrUpdateSupplier(editIntent);

    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, name, name_en, address, notes FROM suppliers WHERE id = ?',
      variables: const <Variable<Object>>[Variable<String>(supplierId)],
    ).get();
    expect(rows, hasLength(1));
    expect(rows.single.read<String>('name'), 'After retry');
    expect(rows.single.read<String>('name_en'), 'After retry');
    expect(rows.single.read<String>('address'), 'Persisted retry address');
    expect(rows.single.read<String>('notes'), 'Same stable supplier identity');
  });
}
