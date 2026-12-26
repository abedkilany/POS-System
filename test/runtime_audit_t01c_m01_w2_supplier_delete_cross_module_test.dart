import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/suppliers/suppliers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'supplier deletion tombstones its supplier price once when the request is replayed',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const supplierId = 'm01-w2-supplier-delete-cross-module';
      const productId = 'm01-w2-supplier-delete-product';
      const priceId = 'm01-w2-supplier-delete-price';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SUPPLIER-DELETE',
          name: 'M01 W2 supplier delete product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: supplierId,
          name: 'M01 W2 supplier with price',
          phone: '',
          address: '',
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: priceId,
          productId: productId,
          supplierId: supplierId,
          cost: 8,
        ),
      );

      await store.commerce.deleteSupplier(supplierId);
      await store.commerce.deleteSupplier(supplierId);

      final db = SqliteMigrationManager.database!;
      final supplier = await db.customSelect(
        'SELECT deleted_at FROM suppliers WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(supplierId),
        ],
      ).getSingle();
      final price = await db.customSelect(
        'SELECT deleted_at FROM supplier_product_prices WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(priceId),
        ],
      ).getSingle();
      final events = await db.customSelect(
        "SELECT entity_type, operation FROM sync_events "
        "WHERE ((entity_type = 'supplier' AND entity_id = ?) "
        "OR (entity_type = 'supplier_product_price' AND entity_id = ?)) "
        "AND operation = 'delete'",
        variables: const <Variable<Object>>[
          Variable<String>(supplierId),
          Variable<String>(priceId),
        ],
      ).get();

      expect(supplier.read<String>('deleted_at'), isNotEmpty);
      expect(price.read<String>('deleted_at'), isNotEmpty);
      expect(events, hasLength(2));
      expect(
        events.map((row) => row.read<String>('entity_type')).toSet(),
        <String>{'supplier', 'supplier_product_price'},
      );
      expect(events.every((row) => row.read<String>('operation') == 'delete'),
          isTrue);
      expect(store.commerce.suppliers.singleWhere((item) => item.id == supplierId).isDeleted,
          isTrue);
      expect(
        store.commerce.supplierProductPricesForProduct(productId)
            .singleWhere((item) => item.id == priceId)
            .isDeleted,
        isTrue,
      );
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-SUP003-NORMAL supplier owner action deletes confirmed supplier',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const supplierId = 'm01-w2-supplier-owner-delete';
      const supplierName = 'M01 W2 owner-route supplier';
      await store.commerce.addOrUpdateSupplier(
        const Supplier(id: supplierId, name: supplierName, phone: '', address: ''),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-supplier-deleter',
          fullName: 'M01 W2 supplier deleter',
          username: 'm01-w2-supplier-deleter',
          roleId: 'm01-w2-supplier-deleter-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 supplier deleter',
        permissions: const <AppPermission>{AppPermission.suppliersView, AppPermission.suppliersManage},
        rememberLogin: false,
      );

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SuppliersPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(supplierName), findsOneWidget);
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      await tester.tap(find.byTooltip(tr.text('delete')).last);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('confirm_delete')), findsOneWidget);
      await tester.tap(find.text(tr.text('delete')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, deleted_at FROM suppliers WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(supplierId)],
      ).getSingle();
      expect(persisted.read<String>('id'), supplierId);
      expect(persisted.read<String>('deleted_at'), isNotEmpty);
    },
  );

}
