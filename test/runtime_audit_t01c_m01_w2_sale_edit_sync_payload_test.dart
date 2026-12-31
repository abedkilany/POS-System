import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-SAL005-SYNC posted sale edit persists its exact edit_repost payload',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-sale-edit-sync-coffee',
          code: 'M01-W2-SALE-EDIT-SYNC-COFFEE',
          name: 'M01 W2 sale edit sync coffee',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w2-sale-edit-sync-tea',
          code: 'M01-W2-SALE-EDIT-SYNC-TEA',
          name: 'M01 W2 sale edit sync tea',
          stock: 0,
          price: 20,
          cost: 6,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'm01-w2-sale-edit-sync-supplier',
        supplierName: 'M01 W2 sale edit sync supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w2-sale-edit-sync-coffee',
            productName: 'M01 W2 sale edit sync coffee',
            quantity: 5,
            unitCost: 4,
          ),
          PurchaseItem(
            productId: 'm01-w2-sale-edit-sync-tea',
            productName: 'M01 W2 sale edit sync tea',
            quantity: 3,
            unitCost: 6,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerId: 'm01-w2-sale-edit-sync-customer',
        customerName: 'M01 W2 sale edit sync customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-sale-edit-sync-coffee',
            productName: 'M01 W2 sale edit sync coffee',
            quantity: 2,
            unitPrice: 10,
          ),
          SaleItem(
            productId: 'm01-w2-sale-edit-sync-tea',
            productName: 'M01 W2 sale edit sync tea',
            quantity: 1,
            unitPrice: 20,
          ),
        ],
      );
      final before = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, version, total FROM sales WHERE id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(before.read<int>('version'), sale.version);
      expect((before.read<num>('total')).toDouble(), 40);

      final edited = await store.commerce.editPostedSale(
        saleId: sale.id,
        expectedVersion: sale.version,
        customerName: sale.customerName,
        customerId: sale.customerId,
        items: const <SaleItem>[
          SaleItem(
            productId: 'm01-w2-sale-edit-sync-coffee',
            productName: 'M01 W2 sale edit sync coffee',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );
      expect(edited.version, sale.version + 1);
      expect(edited.total, 10);
      final durableSale = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT version, total FROM sales WHERE id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(durableSale.read<int>('version'), edited.version);
      expect((durableSale.read<num>('total')).toDouble(), 10);

      final events = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT operation, payload_json FROM pending_sync_changes
        WHERE entity_type = 'sale' AND entity_id = ?
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      final editEvents = events
          .where((row) => row.read<String>('operation') == 'edit_repost')
          .toList(growable: false);
      expect(editEvents, hasLength(1));
      final payload = jsonDecode(
        editEvents.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(payload['id'], sale.id);
      expect(payload['invoiceNo'], sale.invoiceNo);
      expect(payload['version'], edited.version);
      expect((payload['total'] as num).toDouble(), 10);
      expect(payload['items'], hasLength(1));
      final item = (payload['items'] as List).single as Map;
      expect(item['productId'], 'm01-w2-sale-edit-sync-coffee');
      expect((item['quantity'] as num).toDouble(), 1);
      expect((item['unitPrice'] as num).toDouble(), 10);
      expect(payload['_syncV2'], isA<Map>());
    },
  );
}
