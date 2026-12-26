import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'audit-w3-pur020-owner-product';
const _supplierId = 'audit-w3-pur020-owner-supplier';

Future<Map<String, Object?>> _purchaseHeader(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT id, status, version, payment_status, paid_amount, supplier_id, '
    'sync_status '
    'FROM purchases WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return <String, Object?>{
    'id': row.read<String>('id'),
    'status': row.read<String>('status'),
    'version': row.read<int>('version'),
    'payment_status': row.read<String>('payment_status'),
    'paid_amount': row.read<double>('paid_amount'),
    'supplier_id': row.read<String>('supplier_id'),
    'sync_status': row.read<String>('sync_status'),
  };
}

Future<Map<String, Object?>> _purchaseLine(String id) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT product_id, quantity, unit_cost FROM purchase_items '
    'WHERE purchase_id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return <String, Object?>{
    'product_id': row.read<String>('product_id'),
    'quantity': row.read<double>('quantity'),
    'unit_cost': row.read<double>('unit_cost'),
  };
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: PurchasesPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-PUR020-NORMAL-OWNER-ROUTE.
  testWidgets(
    'owner detail route edits a received purchase and reposts stock and journal state',
    (tester) async {
      // AUD-T01C-M01-W3-PUR020-SYNC
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: _productId,
        code: 'AUD-W3-PUR020-OWNER',
        name: 'PUR020 owner-route product',
        stock: 0,
        price: 20,
        cost: 6,
      ));
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: _supplierId,
          name: 'PUR020 owner-route supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: _supplierId,
        supplierName: 'PUR020 owner-route supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: _productId,
            productName: 'PUR020 owner-route product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
      );
      expect(purchase.isReceived, isTrue);
      final originalHeader = await _purchaseHeader(purchase.id);
      final originalLine = await _purchaseLine(purchase.id);
      final originalJournal = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, status FROM journal_entries WHERE reference_type = 'purchase' "
        'AND reference_id = ? AND deleted_at = \'\'',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(originalJournal.read<String>('status'), 'posted');

      // Use a direct host transport so this mutation retains a durable pending
      // outbox row instead of the local-only test default completing it.
      await store.runtime.updateIdentity(
        store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.textContaining(purchase.purchaseNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('edit_purchase')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('edit')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.enterText(
        find.widgetWithText(TextFormField, tr.text('quantity')).last,
        '3',
      );
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (find.text(tr.text('update_supplier_prices')).evaluate().isNotEmpty) {
        await tester.tap(find.text(tr.text('no')).last);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      final updatedHeader = await _purchaseHeader(purchase.id);
      final updatedLine = await _purchaseLine(purchase.id);
      expect(updatedHeader['status'], 'Received');
      expect(updatedHeader['version'], greaterThan(originalHeader['version'] as int));
      expect(updatedHeader['sync_status'], 'pending');
      expect(updatedHeader['payment_status'], originalHeader['payment_status']);
      expect(updatedHeader['paid_amount'], originalHeader['paid_amount']);
      expect(updatedHeader['supplier_id'], _supplierId);
      expect(updatedLine['product_id'], _productId);
      expect(updatedLine['quantity'], 3);
      expect(updatedLine['unit_cost'], originalLine['unit_cost']);
      expect(await store.inventory.totalStockFromSqlite(_productId), 3);

      final movements = await SqliteMigrationManager.database!.customSelect(
        'SELECT movement_type, quantity FROM stock_movements '
        'WHERE reference_id = ? AND deleted_at = \'\' ORDER BY movement_date, id',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(movements.length, 3);
      expect(
        movements.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('quantity'),
        ),
        3,
      );

      final originalState = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.read<String>('id')),
        ],
      ).getSingle();
      expect(originalState.read<String>('status'), 'reversed');
      final reversal = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, status, reversed_entry_id FROM journal_entries '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(originalState.read<String>('reversed_by_entry_id')),
        ],
      ).getSingle();
      expect(reversal.read<String>('status'), 'posted');
      expect(reversal.read<String>('reversed_entry_id'),
          originalJournal.read<String>('id'));
      final replacement = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, status FROM journal_entries WHERE reference_type = 'purchase' "
        'AND reference_id LIKE ? AND status = \'posted\' AND deleted_at = \'\'',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:purchase_edit:v%'),
        ],
      ).get();
      expect(replacement, hasLength(1));

      final purchaseEvents = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, operation, store_id, branch_id, payload_json, is_synced "
        "FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? "
        "AND operation = 'edit_repost'",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(purchaseEvents, hasLength(1));
      final editEvent = purchaseEvents.single;
      expect(editEvent.read<int>('is_synced'), 0);
      expect(editEvent.read<String>('store_id'), store.runtime.identity.storeId);
      expect(editEvent.read<String>('branch_id'), store.runtime.identity.branchId);
      final eventPayload = jsonDecode(editEvent.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(eventPayload['id'], purchase.id);
      expect(eventPayload['syncStatus'], 'pending');
      expect(eventPayload['storeId'], store.runtime.identity.storeId);
      expect(eventPayload['branchId'], store.runtime.identity.branchId);
      final eventItems = (eventPayload['items'] as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(growable: false);
      expect(eventItems.single['productId'], _productId);
      expect(eventItems.single['quantity'], 3);

      final pendingChange = await SqliteMigrationManager.database!.customSelect(
        'SELECT entity_type, entity_id, operation, store_id, branch_id '
        'FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(editEvent.read<String>('id')),
        ],
      ).get();
      expect(pendingChange, hasLength(1));
      expect(pendingChange.single.read<String>('entity_type'), 'purchase');
      expect(pendingChange.single.read<String>('entity_id'), purchase.id);
      expect(pendingChange.single.read<String>('operation'), 'edit_repost');
      expect(
        pendingChange.single.read<String>('store_id'),
        store.runtime.identity.storeId,
      );
      expect(
        pendingChange.single.read<String>('branch_id'),
        store.runtime.identity.branchId,
      );

      final queuedChange = await SqliteMigrationManager.database!.customSelect(
        'SELECT target, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(editEvent.read<String>('id')),
        ],
      ).getSingle();
      expect(queuedChange.read<String>('target'), 'host');
      expect(queuedChange.read<String>('status'), 'pending');

      final snapshotChunks = await store.sync.exportSnapshotChunks(
        kind: 'full_store',
        sectionIds: <String>{
          UnifiedSnapshotCatalog.salesAndPurchases.id,
          UnifiedSnapshotCatalog.inventoryMovements.id,
        },
      );
      expect(snapshotChunks, isNotEmpty);
      expect(
        snapshotChunks.where((chunk) => chunk['collection'] == 'purchases'),
        isNotEmpty,
      );
      expect(
        snapshotChunks.where((chunk) => chunk['collection'] == 'stockMovements'),
        isNotEmpty,
      );
      expect(
        snapshotChunks.every(
          (chunk) =>
              chunk['storeId'] == store.runtime.identity.storeId &&
              chunk['branchId'] == store.runtime.identity.branchId,
        ),
        isTrue,
      );
      final snapshot = store.sync.snapshotPayloadFromChunks(snapshotChunks);
      final exportedPurchase = (snapshot['purchases'] as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .singleWhere((item) => item['id'] == purchase.id);
      expect(exportedPurchase['version'], updatedHeader['version']);
      expect(exportedPurchase['storeId'], store.runtime.identity.storeId);
      expect(exportedPurchase['branchId'], store.runtime.identity.branchId);
      final exportedItems = (exportedPurchase['items'] as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(growable: false);
      expect(exportedItems, hasLength(1));
      expect(exportedItems.single['productId'], _productId);
      expect(exportedItems.single['quantity'], 3);

      final exportedMovements = (snapshot['stockMovements'] as List<dynamic>)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .where((item) => item['referenceId'] == purchase.id)
          .toList(growable: false);
      expect(exportedMovements, hasLength(3));
      expect(
        exportedMovements.fold<double>(
          0,
          (total, movement) => total + (movement['quantity'] as num).toDouble(),
        ),
        3,
      );
      expect(
        exportedMovements.every(
          (movement) =>
              movement['storeId'] == store.runtime.identity.storeId &&
              movement['branchId'] == store.runtime.identity.branchId,
        ),
        isTrue,
      );
    },
  );
}
