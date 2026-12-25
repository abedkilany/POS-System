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
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
      final draftMovements = await db.customSelect(
        'SELECT id, movement_type, quantity FROM stock_movements '
        'WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(draftMovements, isEmpty);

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

  test(
    'failed draft line replacement leaves purchase and queue unchanged',
    () async {
      const productId = 'm01-w1-purchase-draft-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-DRAFT-FAILURE',
          name: 'M01 W1 draft failure product',
          stock: 0,
          price: 9,
          cost: 4,
        ),
      );
      final draft = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-draft-failure-supplier',
        supplierName: 'M01 W1 draft failure supplier',
        receiveNow: false,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft failure product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      Future<Map<String, Object?>> purchaseSnapshot() async =>
          (await db.customSelect(
            'SELECT status, version, supplier_id, payment_status, paid_amount, '
            'sync_status FROM purchases WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(draft.id)],
          ).getSingle())
              .data;
      Future<List<Map<String, Object?>>> lineSnapshot() async =>
          (await db.customSelect(
            'SELECT product_id, quantity, unit_cost FROM purchase_items '
            'WHERE purchase_id = ? ORDER BY rowid',
            variables: <Variable<Object>>[Variable<String>(draft.id)],
          ).get())
              .map((row) => Map<String, Object?>.from(row.data))
              .toList();
      Future<List<Map<String, Object?>>> eventSnapshot() async =>
          (await db.customSelect(
            'SELECT operation, payload_json FROM sync_events '
            "WHERE entity_type = 'purchase' AND entity_id = ? ORDER BY rowid",
            variables: <Variable<Object>>[Variable<String>(draft.id)],
          ).get())
              .map((row) => Map<String, Object?>.from(row.data))
              .toList();
      final beforePurchase = await purchaseSnapshot();
      final beforeLines = await lineSnapshot();
      final beforeEvents = await eventSnapshot();
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w1_fail_draft_purchase_update
        BEFORE UPDATE ON purchases
        WHEN NEW.id = '${draft.id}'
        BEGIN SELECT RAISE(ABORT, 'injected draft update failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.updatePurchaseDraft(
            purchaseId: draft.id,
            expectedVersion: draft.version,
            supplierId: draft.supplierId,
            supplierName: draft.supplierName,
            items: const <PurchaseItem>[
              PurchaseItem(
                productId: productId,
                productName: 'M01 W1 draft failure product',
                quantity: 3,
                unitCost: 7,
              ),
            ],
            paymentStatus: 'credit',
            paymentMethod: 'Credit',
          ),
          throwsA(anything),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_fail_draft_purchase_update',
        );
      }
      expect(await purchaseSnapshot(), beforePurchase);
      expect(await lineSnapshot(), beforeLines);
      expect(await eventSnapshot(), beforeEvents);
      final inMemory = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(inMemory.isDraft, isTrue);
      expect(inMemory.version, draft.version);
      expect(inMemory.supplierId, draft.supplierId);
      expect(inMemory.paymentStatus, draft.paymentStatus);
      expect(inMemory.paymentMethod, draft.paymentMethod);
      expect(inMemory.paidAmount, draft.paidAmount);
      expect(inMemory.subtotal, draft.subtotal);
      expect(inMemory.syncStatus, draft.syncStatus);
      expect(inMemory.items, hasLength(1));
      expect(inMemory.items.single.productId, productId);
      expect(inMemory.items.single.quantity, 2);
      expect(inMemory.items.single.unitCost, 4);
    },
  );

  test(
    'zero-quantity draft replacement is rejected without writes',
    () async {
      const productId = 'm01-w1-purchase-draft-boundary-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-DRAFT-BOUNDARY',
          name: 'M01 W1 draft boundary product',
          stock: 0,
          price: 9,
          cost: 4,
        ),
      );
      final draft = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-draft-boundary-supplier',
        supplierName: 'M01 W1 draft boundary supplier',
        receiveNow: false,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft boundary product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      final beforePurchase = await db.customSelect(
        'SELECT status, version, payment_status, sync_status '
        'FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      final beforeLines = await db.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      final beforeEvents = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      await expectLater(
        store.commerce.updatePurchaseDraft(
          purchaseId: draft.id,
          expectedVersion: draft.version,
          supplierId: draft.supplierId,
          supplierName: draft.supplierName,
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: productId,
              productName: 'M01 W1 draft boundary product',
              quantity: 0,
              unitCost: 4,
            ),
          ],
        ),
        throwsArgumentError,
      );
      final afterPurchase = await db.customSelect(
        'SELECT status, version, payment_status, sync_status '
        'FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      final afterLines = await db.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      final afterEvents = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      expect(afterPurchase.data, beforePurchase.data);
      expect(afterLines, hasLength(1));
      expect(afterLines.single.data, beforeLines.single.data);
      expect(afterEvents.data, beforeEvents.data);
      final inMemory = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id == draft.id,
      );
      expect(inMemory.version, draft.version);
      expect(inMemory.items.single.quantity, 2);
      expect(inMemory.items.single.unitCost, 4);
    },
  );

  test(
    'editing a draft back preserves both update events and original values',
    () async {
      const productId = 'm01-w1-purchase-draft-reversal-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-DRAFT-REVERSAL',
          name: 'M01 W1 draft reversal product',
          stock: 0,
          price: 9,
          cost: 4,
        ),
      );
      final draft = await store.commerce.createPurchase(
        supplierId: 'm01-w1-purchase-draft-reversal-supplier',
        supplierName: 'M01 W1 draft reversal supplier',
        receiveNow: false,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft reversal product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
      );
      final firstEdit = await store.commerce.updatePurchaseDraft(
        purchaseId: draft.id,
        expectedVersion: draft.version,
        supplierId: draft.supplierId,
        supplierName: draft.supplierName,
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft reversal product',
            quantity: 3,
            unitCost: 7,
          ),
        ],
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      final reverted = await store.commerce.updatePurchaseDraft(
        purchaseId: firstEdit.id,
        expectedVersion: firstEdit.version,
        supplierId: firstEdit.supplierId,
        supplierName: firstEdit.supplierName,
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W1 draft reversal product',
            quantity: 2,
            unitCost: 4,
          ),
        ],
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(reverted.id, draft.id);
      expect(reverted.version, draft.version + 2);
      expect(reverted.items, hasLength(1));
      expect(reverted.items.single.quantity, 2);
      expect(reverted.items.single.unitCost, 4);
      expect(reverted.subtotal, 8);
      final db = SqliteMigrationManager.database!;
      final persisted = await db.customSelect(
        'SELECT id, version, status FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).getSingle();
      expect(persisted.read<String>('id'), draft.id);
      expect(persisted.read<int>('version'), draft.version + 2);
      expect(persisted.read<String>('status'), 'Draft');
      final persistedLines = await db.customSelect(
        'SELECT product_id, quantity, unit_cost FROM purchase_items '
        'WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(persistedLines, hasLength(1));
      expect(persistedLines.single.read<String>('product_id'), productId);
      expect(persistedLines.single.read<double>('quantity'), 2);
      expect(persistedLines.single.read<double>('unit_cost'), 4);
      final history = await db.customSelect(
        "SELECT operation, payload_json FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ? "
        "AND operation = 'update' ORDER BY rowid",
        variables: <Variable<Object>>[Variable<String>(draft.id)],
      ).get();
      expect(history, hasLength(2));
      final firstPayload = jsonDecode(
        history.first.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      final secondPayload = jsonDecode(
        history.last.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(firstPayload['id'], draft.id);
      expect(firstPayload['version'], draft.version + 1);
      expect((firstPayload['items'] as List<dynamic>).single['quantity'], 3);
      expect(secondPayload['id'], draft.id);
      expect(secondPayload['version'], draft.version + 2);
      expect((secondPayload['items'] as List<dynamic>).single['quantity'], 2);
    },
  );
}
