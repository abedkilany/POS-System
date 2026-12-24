import 'package:flutter_test/flutter_test.dart';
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
    'supplier create exposes one normalized supplier in commerce state',
    () async {
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'm01-w1-supplier-create',
          name: '  W1 Supplier Create  ',
          phone: '555-6100',
          address: '61 W1 Supplier Road',
          notes: 'W1 normal create witness',
        ),
      );

      final matches = store.commerce.suppliers
          .where((supplier) => supplier.id == 'm01-w1-supplier-create')
          .toList();
      expect(matches, hasLength(1));
      expect(matches.single.name, 'W1 Supplier Create');
      expect(matches.single.phone, '555-6100');
      expect(matches.single.address, '61 W1 Supplier Road');
      expect(matches.single.notes, 'W1 normal create witness');
      expect(matches.single.isDeleted, isFalse);
    },
  );
}
