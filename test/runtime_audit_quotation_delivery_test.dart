import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _storeWithStock() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-quote-product', code: 'AUD-Q', stock: 0, price: 10, cost: 4));
  await store.commerce.createPurchase(
    supplierId: 'audit-supplier', supplierName: 'Audit supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [PurchaseItem(productId: 'audit-quote-product',
      productName: 'Coffee', quantity: 5, unitCost: 4)]);
  return store;
}

Future<AppStore> _reopenStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final foundation =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(foundation.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
  final reopened = AppStore();
  addTearDown(() async {
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  });
  await reopened.runtime.initialize();
  return reopened;
}

const _line = <SaleItem>[
  SaleItem(productId: 'audit-quote-product', productName: 'Coffee',
    quantity: 2, unitPrice: 10)
];

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('quotation validation rejects empty, missing-product and excessive discount inputs', () async {
    final store = await _storeWithStock();
    final before = store.commerce.saleQuotations.length;
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: const []), throwsArgumentError);
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer',
      items: const [SaleItem(productId: 'missing', productName: 'Missing',
        quantity: 1, unitPrice: 10)]), throwsArgumentError);
    await expectLater(store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: _line, discount: 21),
      throwsArgumentError);
    expect(store.commerce.saleQuotations.length, before);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });

  test('quotation draft has no stock or accounting effect until conversion', () async {
    final store = await _storeWithStock();
    final beforeSales = store.commerce.sales.length;
    final quotation = await store.commerce.createSaleQuotation(
      customerName: 'Audit customer', customerId: 'audit-customer',
      items: _line, discount: 2, note: 'audit');
    expect(quotation.status, 'Draft');
    expect(quotation.customerId, 'audit-customer');
    expect(quotation.total, 18);
    expect(store.commerce.sales.length, beforeSales);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);

    final sale = await store.commerce.convertSaleQuotationToSale(
      quotation.id, paymentMethod: 'Credit', paymentStatus: 'credit');
    expect(sale.total, 18);
    expect(sale.customerId, 'audit-customer');
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 3);
    final converted = store.commerce.saleQuotations.singleWhere((q) => q.id == quotation.id);
    expect(converted.isConverted, isTrue);
    expect(converted.convertedSaleId, sale.id);
    await expectLater(store.commerce.convertSaleQuotationToSale(quotation.id),
      throwsStateError);
  });

  test('deleting a quotation has no effect on sales or stock', () async {
    final store = await _storeWithStock();
    final quotation = await store.commerce.createSaleQuotation(
      customerName: 'Audit customer', items: _line);
    final salesBefore = store.commerce.sales.length;
    await store.commerce.deleteSaleQuotation(quotation.id);
    final deleted = store.commerce.saleQuotations.singleWhere((q) => q.id == quotation.id);
    expect(deleted.isDeleted, isTrue);
    final db = SqliteMigrationManager.database!;
    final persisted = await db.customSelect(
      'SELECT quotation_no, deleted_at FROM sale_quotations WHERE id = ?',
      variables: [Variable<String>(quotation.id)],
    ).getSingle();
    expect(persisted.read<String>('quotation_no'), quotation.quotationNo);
    expect(
      DateTime.parse(persisted.read<String>('deleted_at')).toUtc(),
      deleted.deletedAt!.toUtc(),
    );
    expect(store.commerce.sales.length, salesBefore);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });

  test('a draft quotation retains its saved terms and line after SQLite reopen',
      () async {
    final store = await _storeWithStock();
    final deadline = DateTime.utc(2031, 4, 30);
    final created = await store.commerce.createSaleQuotation(
      customerName: '  Warehouse customer  ',
      items: _line,
      discount: 2,
      note: '  Collection at warehouse  ',
      validUntil: deadline,
    );

    final reopened = await _reopenStore();
    final db = SqliteMigrationManager.database!;
    final quote = await db.customSelect(
      '''
      SELECT quotation_no, customer_name, status, discount,
             invoice_currency, note, valid_until
      FROM sale_quotations WHERE id = ? AND deleted_at = ''
      ''',
      variables: [Variable<String>(created.id)],
    ).getSingle();
    expect(quote.read<String>('quotation_no'), created.quotationNo);
    expect(quote.read<String>('customer_name'), 'Warehouse customer');
    expect(quote.read<String>('status'), 'Draft');
    expect(quote.read<double>('discount'), 2);
    expect(quote.read<String>('invoice_currency'), 'USD');
    expect(quote.read<String>('note'), 'Collection at warehouse');
    expect(DateTime.parse(quote.read<String>('valid_until')).toUtc(), deadline);

    final line = await db.customSelect(
      '''
      SELECT product_id, quantity, unit_price FROM sale_quotation_items
      WHERE sale_quotation_id = ?
      ''',
      variables: [Variable<String>(created.id)],
    ).getSingle();
    expect(line.read<String>('product_id'), 'audit-quote-product');
    expect(line.read<double>('quantity'), 2);
    expect(line.read<double>('unit_price'), 10);

    final restored = reopened.commerce.saleQuotations.singleWhere(
      (quote) => quote.quotationNo == created.quotationNo && !quote.isDeleted,
    );
    expect(restored.id, created.id);
    expect(restored.total, 18);
    expect(restored.validUntil?.toUtc(), deadline);
    expect(await reopened.inventory.totalStockFromSqlite('audit-quote-product'),
        5);
  });

  test('delivery note creation is idempotent and never posts stock a second time', () async {
    final store = await _storeWithStock();
    final sale = await store.commerce.createSale(
      customerName: 'Audit customer', paymentMethod: 'Credit',
      paymentStatus: 'credit', items: _line);
    final stockAfterSale = await store.inventory.totalStockFromSqlite('audit-quote-product');
    final note = await store.commerce.createDeliveryNoteFromSale(sale.id, note: 'deliver');
    final retry = await store.commerce.createDeliveryNoteFromSale(sale.id, note: 'ignored on retry');
    expect(retry.id, note.id);
    expect(note.saleId, sale.id);
    expect(note.invoiceNo, sale.invoiceNo);
    expect(note.items.single.quantity, 2);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
    await store.commerce.markDeliveryNoteDelivered(note.id);
    expect(store.commerce.deliveryNotes.singleWhere((n) => n.id == note.id).isDelivered, isTrue);
    await store.commerce.markDeliveryNoteDelivered(note.id);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
    await store.commerce.deleteDeliveryNote(note.id);
    expect(store.commerce.deliveryNotes.singleWhere((n) => n.id == note.id).isDeleted, isTrue);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), stockAfterSale);
  });

  test('cancelled sale cannot create a delivery note', () async {
    final store = await _storeWithStock();
    final sale = await store.commerce.createSale(
      customerName: 'Audit customer', paymentMethod: 'Credit',
      paymentStatus: 'credit', items: _line);
    await store.commerce.cancelSale(sale.id);
    await expectLater(store.commerce.createDeliveryNoteFromSale(sale.id),
      throwsStateError);
    expect(store.commerce.deliveryNotes, isEmpty);
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
  });

  test('a draft delivery note and its create event survive SQLite reopen',
      () async {
    final store = await _storeWithStock();
    final sale = await store.commerce.createSale(
      customerName: 'Delivery evidence customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: _line,
    );
    final created = await store.commerce.createDeliveryNoteFromSale(
      sale.id,
      note: '  Leave at receiving  ',
    );
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 3);

    final reopened = await _reopenStore();
    final db = SqliteMigrationManager.database!;

    final note = await db.customSelect(
      '''
      SELECT id, delivery_no, invoice_no, customer_name, status, note
      FROM delivery_notes WHERE sale_id = ? AND deleted_at = ''
      ''',
      variables: [Variable<String>(sale.id)],
    ).getSingle();
    expect(note.read<String>('id'), created.id);
    expect(note.read<String>('delivery_no'), created.deliveryNo);
    expect(note.read<String>('invoice_no'), sale.invoiceNo);
    expect(note.read<String>('customer_name'), 'Delivery evidence customer');
    expect(note.read<String>('status'), 'Draft');
    expect(note.read<String>('note'), 'Leave at receiving');

    final item = await db.customSelect(
      '''
      SELECT product_id, quantity, unit_price FROM delivery_note_items
      WHERE delivery_note_id = ?
      ''',
      variables: [Variable<String>(created.id)],
    ).getSingle();
    expect(item.read<String>('product_id'), 'audit-quote-product');
    expect(item.read<double>('quantity'), 2);
    expect(item.read<double>('unit_price'), 10);

    final event = await db.customSelect(
      '''
      SELECT operation, payload_json FROM sync_events
      WHERE entity_type = 'delivery_note' AND entity_id = ?
      ''',
      variables: [Variable<String>(created.id)],
    ).getSingle();
    expect(event.read<String>('operation'), 'create');
    final payload = jsonDecode(event.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(payload['id'], created.id);
    expect(payload['saleId'], sale.id);
    expect(payload['status'], 'Draft');
    expect(payload['note'], 'Leave at receiving');
    expect(payload['items'], [
      allOf(
        containsPair('productId', 'audit-quote-product'),
        containsPair('quantity', 2),
      ),
    ]);

    final restored = reopened.commerce.deliveryNotes.singleWhere(
      (note) => note.saleId == sale.id && !note.isDeleted,
    );
    expect(restored.id, created.id);
    expect(restored.status, 'Draft');
    expect(restored.items.single.quantity, 2);
    expect(await reopened.inventory.totalStockFromSqlite('audit-quote-product'),
        3);
  });
}
