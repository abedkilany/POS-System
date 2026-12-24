import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('quick customer creation persists the selected customer fields',
      () async {
    final store = await phase5.readyPhase5SqliteStore();
    addTearDown(phase5.shutdownPhase5SqliteStoreForTesting);
    const customerId = 'm01w3-quick-customer-storage';
    await store.commerce.addOrUpdateCustomer(
      Customer(
        id: customerId,
        name: 'M01 W3 Quick Customer',
        phone: '+96170123456',
        address: 'Tripoli',
      ),
    );

    final inMemory = store.commerce.customers
        .singleWhere((customer) => customer.id == customerId);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, name, phone, address, deleted_at FROM customers "
      "WHERE id = ? AND deleted_at = ''",
      variables: const <Variable<Object>>[Variable<String>(customerId)],
    ).get();
    expect(persisted, hasLength(1));
    final row = persisted.single;
    expect(row.read<String>('id'), inMemory.id);
    expect(row.read<String>('name'), inMemory.name);
    expect(row.read<String>('phone'), inMemory.phone);
    expect(row.read<String>('address'), inMemory.address);
  });
}
