import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'expiry product with opening stock fails without persisting the product',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await expectLater(
        store.catalog.addOrUpdateProduct(
          support
              .phase5Product(
                id: 'audit-r60-expiry-product',
                code: 'AUD-R60',
                stock: 3,
              )
              .copyWith(expiryTrackingEnabled: true),
        ),
        throwsA(isA<LocalizedDomainException>()),
      );

      expect(
        store.catalog.products.any(
          (item) => item.id == 'audit-r60-expiry-product',
        ),
        isFalse,
      );
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r60-expiry-product'),
        ],
      ).getSingle();
      expect(row.read<int>('count'), 0);
    },
  );
}
