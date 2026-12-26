import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-021-FA-01 failed supplier price delete exposes split state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'w3-prd021-failure-product';
      const supplierId = 'w3-prd021-failure-supplier';
      const priceId = 'w3-prd021-failure-price';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'W3-PRD021-FA',
        stock: 0,
      ));
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: supplierId,
          name: 'W3 PRD021 Failure Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: priceId,
          productId: productId,
          supplierId: supplierId,
          cost: 4.25,
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w3-prd021-manager',
          fullName: 'W3 PRD021 Manager',
          username: 'w3-prd021-manager',
          passwordHash: '',
          roleId: 'w3-prd021-manager-role',
          extraPermissions: <String>{AppPermission.suppliersManage},
        ),
        currentRole: 'w3-prd021-manager-role',
        permissions: const <String>{AppPermission.suppliersManage},
        rememberLogin: false,
      );

      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER w3_abort_supplier_price_delete
        BEFORE UPDATE ON supplier_product_prices
        WHEN NEW.id = 'w3-prd021-failure-price' AND NEW.deleted_at != ''
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 supplier price persistence failure');
        END
      ''');
      try {
        await expectLater(
          store.commerce.deleteSupplierProductPrice(priceId),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected W3 supplier price persistence failure'),
            ),
          ),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w3_abort_supplier_price_delete',
        );
      }

      final durablePrice = await db.customSelect(
        'SELECT deleted_at FROM supplier_product_prices WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(durablePrice.read<String>('deleted_at'), isEmpty);
      expect(
        store.commerce.supplierProductPriceFor(
          productId: productId,
          supplierId: supplierId,
        ),
        isNull,
      );
      expect(
        store.commerce.supplierProductPricesForProduct(productId),
        isEmpty,
      );
    },
  );
}
