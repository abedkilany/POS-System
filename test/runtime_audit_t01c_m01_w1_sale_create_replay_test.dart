import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sales viewer cannot post a sale or create durable sale effects',
    () async {
      const productId = 'm01-w1-sale-permission-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SALE-PERMISSION',
          name: 'W1 Sale Permission Product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-sale-permission-supplier',
        supplierName: 'W1 Sale Permission Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'W1 Sale Permission Product',
            quantity: 3,
            unitCost: 4,
          ),
        ],
      );
      const grants = <String>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-sale-permission-viewer',
          fullName: 'M01 W1 sale permission viewer',
          username: 'm01-w1-sale-permission-viewer',
          roleId: 'm01-w1-sale-permission-viewer-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W1 sale permission viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewSales, isTrue);
      expect(store.security.hasPermission(AppPermission.salesCreate), isFalse);

      await expectLater(
        store.commerce.createSale(
          customerId: 'm01-w1-sale-permission-customer',
          customerName: 'W1 Sale Permission Customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: productId,
              productName: 'W1 Sale Permission Product',
              quantity: 1,
              unitPrice: 10,
            ),
          ],
        ),
        throwsA(isA<StateError>()),
      );

      final db = SqliteMigrationManager.database!;
      for (final table in <String>[
        'sales',
        'sale_items',
      ]) {
        final row = await db
            .customSelect('SELECT COUNT(*) AS row_count FROM $table')
            .getSingle();
        expect((row.data['row_count'] as num).toInt(), 0, reason: table);
      }
      final saleEvents = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'sale'",
      ).getSingle();
      expect((saleEvents.data['row_count'] as num).toInt(), 0);
      final saleMovements = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM stock_movements "
        "WHERE movement_type = 'sale'",
      ).getSingle();
      expect((saleMovements.data['row_count'] as num).toInt(), 0);
    },
  );

  test(
    'sale creation persists one pending sync event with the sale payload',
    () async {
      const productId = 'm01-w1-sale-sync-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SALE-SYNC',
          name: 'W1 Sale Sync Product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-sale-sync-supplier',
        supplierName: 'W1 Sale Sync Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'W1 Sale Sync Product',
            quantity: 3,
            unitCost: 4,
          ),
        ],
      );

      final sale = await store.commerce.createSale(
        customerId: 'm01-w1-sale-sync-customer',
        customerName: 'W1 Sale Sync Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'W1 Sale Sync Product',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      final persisted = await db.customSelect(
        'SELECT id, sync_status FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('id'), sale.id);
      expect(persisted.single.read<String>('sync_status'), 'pending');

      final events = await db.customSelect(
        "SELECT entity_type, entity_id, operation, payload_json FROM sync_events "
        "WHERE entity_type = 'sale' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('entity_type'), 'sale');
      expect(events.single.read<String>('entity_id'), sale.id);
      expect(events.single.read<String>('operation'), 'create');
      final payload = jsonDecode(events.single.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['id'], sale.id);
      expect(payload['customerId'], 'm01-w1-sale-sync-customer');
      expect(payload['syncStatus'], 'pending');
    },
  );

  test(
    'replaying sale creation persists two sales and applies both stock effects',
    () async {
      const productId = 'm01-w1-sale-create-replay-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SALE-REPLAY',
          name: 'W1 Sale Replay Product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w1-sale-replay-supplier',
        supplierName: 'W1 Sale Replay Supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'W1 Sale Replay Product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );

      Future<Sale> createSameSaleIntent() => store.commerce.createSale(
            customerId: 'm01-w1-sale-replay-customer',
            customerName: 'W1 Sale Replay Customer',
            paymentMethod: 'Credit',
            paymentStatus: 'credit',
            items: const <SaleItem>[
              SaleItem(
                productId: productId,
                productName: 'W1 Sale Replay Product',
                quantity: 2,
                unitPrice: 10,
              ),
            ],
          );

      final first = await createSameSaleIntent();
      final second = await createSameSaleIntent();
      expect(first.id, isNot(second.id));

      final db = SqliteMigrationManager.database!;
      final rows = await db.customSelect(
        "SELECT id, customer_id, customer_name, status, transaction_amount, "
        "paid_amount FROM sales WHERE customer_id = 'm01-w1-sale-replay-customer' "
        'ORDER BY id',
      ).get();
      expect(rows, hasLength(2));
      expect(rows.map((row) => row.read<String>('id')).toSet(),
          <String>{first.id, second.id});
      for (final row in rows) {
        expect(row.read<String>('customer_id'), 'm01-w1-sale-replay-customer');
        expect(row.read<String>('customer_name'), 'W1 Sale Replay Customer');
        expect(row.read<String>('status'), 'Completed');
        expect(row.read<double>('transaction_amount'), 20);
        expect(row.read<double>('paid_amount'), 0);
      }
      expect(await store.inventory.totalStockFromSqlite(productId), 1);

      final movements = await db.customSelect(
        "SELECT reference_id, movement_type, quantity FROM stock_movements "
        "WHERE movement_type = 'sale' AND reference_id IN (?, ?) "
        'ORDER BY reference_id',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(second.id),
        ],
      ).get();
      expect(movements, hasLength(2));
      expect(movements.map((row) => row.read<String>('reference_id')).toSet(),
          <String>{first.id, second.id});
      expect(movements.map((row) => row.read<String>('movement_type')),
          everyElement('sale'));
      expect(movements.map((row) => row.read<double>('quantity')),
          everyElement(-2));
    },
  );
}
