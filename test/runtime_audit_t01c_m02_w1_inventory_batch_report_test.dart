import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/batch_inventory_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/inventory/inventory_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/inventory_batch.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _inventoryHarness(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: InventoryPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-029 batch report reads persisted batch identity and quantity',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final product = support
          .phase5Product(
            id: 'm02-w1-inventory-batch-product',
            code: 'M02-W1-BATCH',
            name: 'M02 W1 batch report product',
            stock: 0,
            cost: 4,
          )
          .copyWith(expiryTrackingEnabled: true, expiryEntryRequired: true);
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 batch report warehouse',
        code: 'M02-W1-BRW',
      );
      final expiry = DateTime.now().add(const Duration(days: 18));
      final database = SqliteMigrationManager.database!;
      await database.transaction(
        () => BatchInventoryService(database).receiveInTransaction(
          product: product,
          warehouseId: warehouse.id,
          purchaseId: 'm02-w1-batch-report-receipt',
          purchaseLineIndex: 0,
          expectedQuantity: 4,
          allocations: <BatchAllocation>[
            BatchAllocation(
              batchId: 'm02-w1-batch-report-lot',
              quantity: 4,
              expirationDate: expiry,
              supplierBatchNumber: 'LOT-M02-W1-REPORT',
            ),
          ],
          receivedAt: DateTime.now(),
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          deviceId: 'm02-w1-batch-report-device',
        ),
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-batch-report-viewer',
          fullName: 'Batch report viewer',
          username: 'm02-w1-batch-report-viewer',
          passwordHash: '',
          roleId: 'm02-w1-batch-report-viewer',
        ),
        currentRole: 'm02-w1-batch-report-viewer',
        permissions: const <String>{AppPermission.inventoryView},
        rememberLogin: false,
      );

      final persisted = await database.customSelect(
        '''
        SELECT b.product_name, b.supplier_batch_number, b.expiration_date,
               b.status, bb.warehouse_id, bb.quantity
        FROM inventory_batches b
        JOIN inventory_batch_balances bb ON bb.batch_id = b.id
        WHERE b.id = ?
        ''',
        variables: const [Variable<String>('m02-w1-batch-report-lot')],
      ).getSingle();
      expect(persisted.read<String>('product_name'), product.name);
      expect(persisted.read<String>('supplier_batch_number'), 'LOT-M02-W1-REPORT');
      expect(persisted.read<String>('warehouse_id'), warehouse.id);
      expect(persisted.read<double>('quantity'), 4);

      await tester.pumpWidget(_inventoryHarness(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unified Batch'));
      await tester.pumpAndSettle();

      expect(find.text(product.name), findsOneWidget);
      expect(find.textContaining('LOT-M02-W1-REPORT'), findsOneWidget);
      expect(find.textContaining('4'), findsWidgets);
      expect(find.textContaining(warehouse.id), findsOneWidget);
      expect(find.textContaining('18 days'), findsOneWidget);
    },
  );
}
