import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'editing a draft purchase persists replacement lines and update sync payload',
    () async {
      const productId = 'm01-w1-purchase-draft-edit-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-DRAFT-EDIT',
          name: 'M01 W1 draft edit product',
          stock: 0,
          price: 9,
          cost: 4,
        ),
      );
      final draft = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-draft-edit-supplier',
        supplierName: 'M01 W1 draft edit supplier',
        receiveNow: false,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft edit product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      expect(draft.isDraft, isTrue);
      expect(draft.subtotal, 8);

      final updated = await store.commerce.updatePurchaseDraft(
        purchaseId: draft.id,
        expectedVersion: draft.version,
        supplierId: draft.supplierId,
        supplierName: draft.supplierName,
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft edit product',
            quantity: 3,
            unitCost: 7,
          ),
        ],
        paymentStatus: 'partial',
        paymentMethod: 'Credit',
        paidAmount: 5,
      );
      expect(updated.version, draft.version + 1);
      expect(updated.status, 'Draft');
      expect(updated.subtotal, 21);
      expect(updated.paidAmount, 5);

      final db = SqliteMigrationManager.database!;
      final persisted = await db.customSelect(
        'SELECT id, status, supplier_id, version, payment_status, paid_amount, '
        'sync_status FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('id'), draft.id);
      expect(persisted.single.read<String>('status'), 'Draft');
      expect(persisted.single.read<String>('supplier_id'), draft.supplierId);
      expect(persisted.single.read<int>('version'), draft.version + 1);
      expect(persisted.single.read<String>('payment_status'), 'partial');
      expect(persisted.single.read<double>('paid_amount'), 5);
      expect(persisted.single.read<String>('sync_status'), 'pending');

      final persistedLines = await db.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(persistedLines, hasLength(1));
      expect(persistedLines.single.read<String>('product_id'), productId);
      expect(persistedLines.single.read<double>('quantity'), 3);
      expect(persistedLines.single.read<double>('unit_cost'), 7);

      final updateEvents = await db.customSelect(
        "SELECT operation, payload_json FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(updateEvents, hasLength(1));
      final payload = jsonDecode(
        updateEvents.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(payload['id'], draft.id);
      expect(payload['version'], draft.version + 1);
      expect(payload['syncStatus'], 'pending');
      expect((payload['items'] as List<dynamic>).single['quantity'], 3);
    },
  );
}
