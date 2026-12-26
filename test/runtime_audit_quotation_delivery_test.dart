import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _addCustomer(AppStore store, String id, String name) =>
    store.commerce.addOrUpdateCustomer(
      Customer(id: id, name: name, phone: '', address: ''),
    );

Future<AppStore> _storeWithStock() async {
  final store = await support.readyPhase5SqliteStore();
  await _addCustomer(store, 'audit-customer', 'Audit customer');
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
  await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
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

  test('quotation conversion rejects missing deleted and already linked quotes',
      () async {
    final store = await _storeWithStock();
    final db = SqliteMigrationManager.database!;
    final deleted = await store.commerce.createSaleQuotation(
      customerName: 'Deleted quote customer', items: _line,
    );
    await store.commerce.deleteSaleQuotation(deleted.id);
    await _addCustomer(store, 'audit-active-quote-customer', 'Active quote customer');
    final ready = await store.commerce.createSaleQuotation(
      customerId: 'audit-active-quote-customer',
      customerName: 'Active quote customer', items: _line,
    );
    final sale = await store.commerce.convertSaleQuotationToSale(
      ready.id, paymentMethod: 'Credit', paymentStatus: 'credit',
    );

    await expectLater(
      store.commerce.convertSaleQuotationToSale('unknown-quote-id'),
      throwsA(isA<ArgumentError>().having(
        (error) => error.message, 'message', 'Quotation not found.',
      )),
    );
    await expectLater(
      store.commerce.convertSaleQuotationToSale(deleted.id),
      throwsA(isA<StateError>().having(
        (error) => error.message, 'message', 'Quotation is deleted.',
      )),
    );
    await expectLater(
      store.commerce.convertSaleQuotationToSale(ready.id),
      throwsA(isA<StateError>().having(
        (error) => error.message, 'message', 'Quotation is already converted.',
      )),
    );

    final invoices = await db.customSelect('''
      SELECT id FROM sales
      WHERE customer_name IN ('Deleted quote customer', 'Active quote customer')
        AND deleted_at = ''
    ''').get();
    expect(invoices.map((row) => row.read<String>('id')), [sale.id]);
    final links = await db.customSelect(
      'SELECT id, status, converted_sale_id, deleted_at FROM sale_quotations '
      'WHERE id IN (?, ?)',
      variables: [Variable<String>(deleted.id), Variable<String>(ready.id)],
    ).get();
    expect(links.map((row) => (
      row.read<String>('id'),
      row.read<String>('status'),
      row.read<String>('converted_sale_id'),
      row.read<String>('deleted_at').isNotEmpty,
    )), unorderedEquals([
      (deleted.id, 'Draft', '', true),
      (ready.id, 'Converted', sale.id, false),
    ]));
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 3);
  });

  test('converted quotation reloads its posted invoice and exact convert event',
      () async {
    final store = await _storeWithStock();
    await _addCustomer(
      store, 'audit-conversion-customer', 'Persisted conversion customer',
    );
    final draft = await store.commerce.createSaleQuotation(
      customerId: 'audit-conversion-customer',
      customerName: 'Persisted conversion customer',
      items: _line,
      discount: 2,
    );
    final sale = await store.commerce.convertSaleQuotationToSale(
      draft.id, paymentMethod: 'Credit', paymentStatus: 'credit',
    );

    final reopened = await _reopenStore();
    final db = SqliteMigrationManager.database!;
    final restored = reopened.commerce.saleQuotations.singleWhere(
      (quote) => quote.id == draft.id && !quote.isDeleted,
    );
    expect(restored.status, 'Converted');
    expect(restored.convertedSaleId, sale.id);
    expect(restored.total, 18);
    final invoice = await db.customSelect(
      '''
      SELECT s.invoice_no, s.customer_id,
             SUM(i.quantity * i.unit_price) - s.discount AS total
      FROM sales s JOIN sale_items i ON i.sale_id = s.id
      WHERE s.id = ? AND s.deleted_at = ''
      GROUP BY s.id
      ''',
      variables: [Variable<String>(restored.convertedSaleId)],
    ).getSingle();
    expect(invoice.read<String>('invoice_no'), sale.invoiceNo);
    expect(invoice.read<String>('customer_id'), 'audit-conversion-customer');
    expect(invoice.read<double>('total'), 18);
    expect(await reopened.inventory.totalStockFromSqlite('audit-quote-product'), 3);

    final event = await db.customSelect(
      "SELECT payload_json FROM sync_events WHERE entity_type = 'sale_quotation' "
      "AND entity_id = ? AND operation = 'convert'",
      variables: [Variable<String>(draft.id)],
    ).getSingle();
    final payload = jsonDecode(event.read<String>('payload_json'))
        as Map<String, dynamic>;
    expect(payload, containsPair('id', draft.id));
    expect(payload, containsPair('convertedSaleId', sale.id));
    expect(payload, containsPair('status', 'Converted'));
    expect(payload, containsPair('customerId', 'audit-conversion-customer'));
    expect(payload, containsPair('discount', 2));
    expect(payload['items'], [
      allOf(
        containsPair('productId', 'audit-quote-product'),
        containsPair('quantity', 2),
        containsPair('unitPrice', 10),
      ),
    ]);
  });

  test('quotation conversion requires both quotation and sales create grants',
      () async {
    final store = await _storeWithStock();
    final db = SqliteMigrationManager.database!;
    await _addCustomer(
      store, 'audit-conversion-clerk-customer', 'Conversion permission customer',
    );
    final quote = await store.commerce.createSaleQuotation(
      customerId: 'audit-conversion-clerk-customer',
      customerName: 'Conversion permission customer', items: _line,
    );

    Future<void> useGrants(Set<String> grants) async {
      await store.security.applySessionUser(
        activeUser: AppUser(
          id: 't01c-quote-clerk', fullName: 'Quotation clerk',
          username: 't01c-quote-clerk', passwordHash: '',
          roleId: 't01c-quote-clerk-role', extraPermissions: grants,
        ),
        currentRole: 'Quotation clerk', permissions: grants, rememberLogin: false,
      );
    }

    Future<void> expectDenied(String allowed, String denied) async {
      await useGrants({allowed});
      expect(store.security.hasPermission(allowed), isTrue);
      expect(store.security.hasPermission(denied), isFalse);
      await expectLater(
        store.commerce.convertSaleQuotationToSale(quote.id),
        throwsA(isA<StateError>().having(
          (error) => error.message, 'missing permission',
          'You do not have permission: $denied',
        )),
      );
      final unchanged = await db.customSelect(
        'SELECT status, converted_sale_id FROM sale_quotations WHERE id = ?',
        variables: [Variable<String>(quote.id)],
      ).getSingle();
      expect(unchanged.data, {'status': 'Draft', 'converted_sale_id': ''});
      expect(await db.customSelect(
        "SELECT id FROM sales WHERE customer_name = 'Conversion permission customer'",
      ).get(), isEmpty);
      expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 5);
    }

    await expectDenied(AppPermission.quotationsManage, AppPermission.salesCreate);
    await expectDenied(AppPermission.salesCreate, AppPermission.quotationsManage);
    await useGrants({AppPermission.quotationsManage, AppPermission.salesCreate});
    expect(store.security.hasPermission(AppPermission.quotationsManage), isTrue);
    expect(store.security.hasPermission(AppPermission.salesCreate), isTrue);
    final sale = await store.commerce.convertSaleQuotationToSale(
      quote.id, paymentMethod: 'Credit', paymentStatus: 'credit',
    );
    final linked = await db.customSelect(
      'SELECT status, converted_sale_id FROM sale_quotations WHERE id = ?',
      variables: [Variable<String>(quote.id)],
    ).getSingle();
    expect(linked.data, {'status': 'Converted', 'converted_sale_id': sale.id});
    expect(await store.inventory.totalStockFromSqlite('audit-quote-product'), 3);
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
      customerId: 'audit-customer', customerName: 'Audit customer', paymentMethod: 'Credit',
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
      customerId: 'audit-customer', customerName: 'Audit customer', paymentMethod: 'Credit',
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
    await _addCustomer(
      store, 'audit-delivery-customer', 'Delivery evidence customer',
    );
    final sale = await store.commerce.createSale(
      customerId: 'audit-delivery-customer',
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

  test('AUD-T01C-M01-W2-DLV001-RESTART delivery note survives SQLite reopen',
      () async {
    final store = await _storeWithStock();
    await _addCustomer(
      store, 'audit-delivery-customer', 'Delivery evidence customer',
    );
    final sale = await store.commerce.createSale(
      customerId: 'audit-delivery-customer',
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
