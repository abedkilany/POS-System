import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'sales page data load backfills a missing posted sale snapshot',
    () async {
      const customerId = 'm01-w1-snapshot-backfill-customer';
      const productId = 'm01-w1-snapshot-backfill-product';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Snapshot Backfill Customer',
          phone: '',
          address: '',
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SNAPSHOT-BACKFILL',
          name: 'M01 W1 Snapshot Backfill Product',
          stock: 0,
          price: 13,
          cost: 5,
        ),
      );
      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'M01 W1 Snapshot Backfill Customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W1 Snapshot Backfill Product',
            quantity: 2,
            unitPrice: 13,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      await db.customUpdate(
        "UPDATE sales SET posted_snapshot_json = '' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      );
      final before = await db.customSelect(
        'SELECT id, invoice_no, customer_id, status, transaction_amount, '
        'posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(before.read<String>('posted_snapshot_json'), isEmpty);

      final pageLoadStore = AppStore();
      addTearDown(pageLoadStore.dispose);
      await pageLoadStore.commerce.ensureSalesLoaded();

      final after = await db.customSelect(
        'SELECT id, invoice_no, customer_id, status, transaction_amount, '
        'posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final snapshotJson = jsonDecode(
        after.read<String>('posted_snapshot_json'),
      ) as Map<String, dynamic>;
      final lines = snapshotJson['lines'] as List<dynamic>;
      final line = lines.single as Map<String, dynamic>;
      final totals = snapshotJson['totals'] as Map<String, dynamic>;
      final party = snapshotJson['party'] as Map<String, dynamic>;

      expect(after.read<String>('id'), sale.id);
      expect(after.read<String>('invoice_no'), sale.invoiceNo);
      expect(after.read<String>('customer_id'), customerId);
      expect(after.read<String>('status'), before.read<String>('status'));
      expect(after.read<double>('transaction_amount'), 26);
      expect(snapshotJson['legacyBackfill'], isTrue);
      expect(snapshotJson['documentType'], 'sale');
      expect(snapshotJson['documentId'], sale.id);
      expect(snapshotJson['documentNumber'], sale.invoiceNo);
      expect(party['id'], customerId);
      expect(party['name'], 'M01 W1 Snapshot Backfill Customer');
      expect(lines, hasLength(1));
      expect(line['productId'], productId);
      expect(line['productName'], 'M01 W1 Snapshot Backfill Product');
      expect(line['quantity'], 2);
      expect(line['unitPrice'], 13);
      expect(line['lineTotal'], 26);
      expect(totals['subtotal'], 26);
      expect(totals['grandTotal'], 26);

      final persistedSnapshot = after.read<String>('posted_snapshot_json');
      final retryStore = AppStore();
      addTearDown(retryStore.dispose);
      await retryStore.commerce.ensureSalesLoaded();
      final afterRetry = await db.customSelect(
        'SELECT COUNT(*) AS row_count FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(afterRetry.read<int>('row_count'), 1);
      final snapshotAfterRetry = await db.customSelect(
        'SELECT posted_snapshot_json FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(
        snapshotAfterRetry.read<String>('posted_snapshot_json'),
        persistedSnapshot,
      );
    },
  );
}
