import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _quoteLines = <SaleItem>[
  SaleItem(productId: 'w08-quote-product', productName: 'W08 Quote Product', quantity: 2, unitPrice: 10),
];

Future<AppStore> _storeWithQuoteStock() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'w08-quote-product', code: 'W08-Q', stock: 0, price: 10, cost: 4,
  ));
  await store.commerce.createPurchase(
    supplierId: 'w08-quote-supplier', supplierName: 'W08 Quote Supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(productId: 'w08-quote-product', productName: 'W08 Quote Product', quantity: 5, unitCost: 4),
    ],
  );
  return store;
}

Future<int> _count(String sql, [List<Object> values = const <Object>[]]) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    sql,
    variables: values.map((value) => Variable<Object>(value)).toList(),
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-W08-QUO001-PERMISSIONS quotation creation requires quotation manage permission',
    () async {
      final store = await _storeWithQuoteStock();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-quotation-reader', fullName: 'W08 quotation reader',
          username: 'w08-quotation-reader', passwordHash: '', roleId: 'w08-quotation-reader-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'W08 quotation reader',
        permissions: const <String>{AppPermission.salesView},
        rememberLogin: false,
      );
      await expectLater(
        store.commerce.createSaleQuotation(customerName: 'W08 Customer', items: _quoteLines),
        throwsStateError,
      );
      expect(store.commerce.saleQuotations, isEmpty);
      expect(await _count("SELECT COUNT(*) AS n FROM sale_quotations WHERE customer_name = 'W08 Customer'"), 0);
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 5);
    },
  );

  test(
    'AUD-T01C-W08-QUO001-SYNC quotation creation persists one document and one sync event',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(
        customerName: 'W08 Quote Sync Customer', customerId: 'w08-quote-sync-customer',
        items: _quoteLines, discount: 2, note: 'W08 sync fixture',
      );
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT quotation_no, status, total FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).getSingle();
      expect(persisted.read<String>('status'), 'Draft');
      expect((persisted.data['total'] as num).toDouble(), 18);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('operation'), 'create');
      expect(events.single.read<String>('payload_json'), contains('W08 Quote Sync Customer'));
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 5);
    },
  );

  test(
    'AUD-T01C-W08-QUO001-CONCURRENCY concurrent quotation numbers remain unique',
    () async {
      final store = await _storeWithQuoteStock();
      final quotes = await Future.wait(<Future<dynamic>>[
        store.commerce.createSaleQuotation(customerName: 'W08 Concurrent Quote A', items: _quoteLines),
        store.commerce.createSaleQuotation(customerName: 'W08 Concurrent Quote B', items: _quoteLines),
      ]);
      expect(quotes, hasLength(2));
      expect(quotes.map((item) => item.id).toSet(), hasLength(2));
      final numbers = quotes.map((item) => item.quotationNo).toSet();
      expect(numbers, hasLength(2));
      expect(await _count("SELECT COUNT(*) AS n FROM sale_quotations WHERE customer_name LIKE 'W08 Concurrent Quote %'"), 2);
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 5);
    },
  );

  test(
    'AUD-T01C-W08-QUO001-FAILURE_ATOMICITY aborted quotation insert leaves no cached or durable document',
    () async {
      final store = await _storeWithQuoteStock();
      await store.runtime.recoverExistingStoreIdentity(
        storeId: 'ST-W08-OUTBOX',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.directConnected,
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_quotation_insert BEFORE INSERT ON sale_quotations
        BEGIN SELECT RAISE(ABORT, 'injected W08 quotation insert failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.createSaleQuotation(customerName: 'W08 Aborted Quote', items: _quoteLines),
          throwsA(anything),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_quotation_insert');
      }
      expect(await _count("SELECT COUNT(*) AS n FROM sale_quotations WHERE customer_name = 'W08 Aborted Quote'"), 0);
      expect(store.commerce.saleQuotations.where((item) => item.customerName == 'W08 Aborted Quote'), isEmpty);
      expect(await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND payload_json LIKE '%W08 Aborted Quote%'"), 0);
    },
  );

  test(
    'AUD-T01C-W08-QUO001-OUTBOX_FAILURE quotation event or queue abort rolls back quote and cache publication',
    () async {
      final store = await _storeWithQuoteStock();
      final database = SqliteMigrationManager.database!;
      for (final trigger in <(String, String)>[
        (
          'w08_abort_quotation_event',
          '''CREATE TRIGGER w08_abort_quotation_event BEFORE INSERT ON sync_events
             WHEN NEW.entity_type = 'sale_quotation'
             BEGIN SELECT RAISE(ABORT, 'injected W08 event failure'); END''',
        ),
        (
          'w08_abort_quotation_queue',
          '''CREATE TRIGGER w08_abort_quotation_queue BEFORE INSERT ON sync_queue
             BEGIN SELECT RAISE(ABORT, 'injected W08 queue failure'); END''',
        ),
      ]) {
        await database.customStatement(trigger.$2);
        try {
          await expectLater(
            store.commerce.createSaleQuotation(
              customerName: 'W08 Outbox Failure ${trigger.$1}',
              items: _quoteLines,
            ),
            throwsA(anything),
          );
        } finally {
          await database.customStatement('DROP TRIGGER IF EXISTS ${trigger.$1}');
        }
        expect(
          store.commerce.saleQuotations.where(
            (item) => item.customerName == 'W08 Outbox Failure ${trigger.$1}',
          ),
          isEmpty,
        );
        expect(
          await _count(
            "SELECT COUNT(*) AS n FROM sale_quotations WHERE customer_name = 'W08 Outbox Failure ${trigger.$1}'",
          ),
          0,
        );
        expect(
          await _count(
            "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND payload_json LIKE '%W08 Outbox Failure ${trigger.$1}%'",
          ),
          0,
        );
      }
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 5);
    },
  );

  test(
    'AUD-T01C-W08-QUO002-CALCULATION conversion keeps independent quote discount total and sale value',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(
        customerName: 'W08 Conversion Customer', customerId: 'w08-conversion-customer',
        items: _quoteLines, discount: 2,
      );
      final sale = await store.commerce.convertSaleQuotationToSale(
        quote.id, paymentMethod: 'Credit', paymentStatus: 'credit',
      );
      expect(quote.items.single.lineTotal, 20);
      expect(quote.discount, 2);
      expect(quote.total, 18);
      expect(sale.total, 18);
      expect(sale.customerId, 'w08-conversion-customer');
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 3);
      expect(await _count("SELECT COUNT(*) AS n FROM sales WHERE id = ? AND transaction_amount = 18", <Object>[sale.id]), 1);
      final linked = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, converted_sale_id FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).getSingle();
      expect(linked.read<String>('status'), 'Converted');
      expect(linked.read<String>('converted_sale_id'), sale.id);
    },
  );

  test(
    'AUD-T01C-W08-DLV001-PERMISSIONS delivery note creation requires delivery manage permission',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delivery Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-delivery-reader', fullName: 'W08 delivery reader',
          username: 'w08-delivery-reader', passwordHash: '', roleId: 'w08-delivery-reader-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'W08 delivery reader',
        permissions: const <String>{AppPermission.salesView},
        rememberLogin: false,
      );
      await expectLater(store.commerce.createDeliveryNoteFromSale(sale.id), throwsStateError);
      expect(store.commerce.deliveryNotes, isEmpty);
      expect(await _count("SELECT COUNT(*) AS n FROM delivery_notes WHERE sale_id = ?", <Object>[sale.id]), 0);
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 3);
    },
  );

  test(
    'AUD-T01C-W08-DLV001-CONCURRENCY parallel note creation produces one delivery document',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delivery Race Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final notes = await Future.wait(<Future<dynamic>>[
        store.commerce.createDeliveryNoteFromSale(sale.id, note: 'W08 race A'),
        store.commerce.createDeliveryNoteFromSale(sale.id, note: 'W08 race B'),
      ]);
      expect(notes.map((item) => item.id).toSet(), hasLength(1));
      expect(await _count('SELECT COUNT(*) AS n FROM delivery_notes WHERE sale_id = ? AND deleted_at = \'\'', <Object>[sale.id]), 1);
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 3);
    },
  );

  test(
    'AUD-T01C-W08-DLV001-FAILURE_ATOMICITY aborted note insert leaves no durable note',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delivery Abort Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_delivery_insert BEFORE INSERT ON delivery_notes
        BEGIN SELECT RAISE(ABORT, 'injected W08 delivery insert failure'); END
      ''');
      try {
        await expectLater(store.commerce.createDeliveryNoteFromSale(sale.id), throwsA(anything));
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_delivery_insert');
      }
      expect(await _count('SELECT COUNT(*) AS n FROM delivery_notes WHERE sale_id = ?', <Object>[sale.id]), 0);
      expect(store.commerce.deliveryNotes, isEmpty);
      expect(await store.inventory.totalStockFromSqlite('w08-quote-product'), 3);
    },
  );

  test(
    'AUD-T01C-W08-QUO003-INVALID_BOUNDARY deleting unknown quotation is a no-op',
    () async {
      final store = await _storeWithQuoteStock();
      await store.commerce.deleteSaleQuotation('w08-quotation-absent');
      expect(await _count("SELECT COUNT(*) AS n FROM sale_quotations WHERE id = 'w08-quotation-absent'"), 0);
      expect(
        await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = 'w08-quotation-absent'"),
        0,
      );
    },
  );

  test(
    'AUD-T01C-W08-QUO003-PERMISSIONS view-only role cannot delete quotation',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Protected Quote', items: _quoteLines);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-quote-delete-reader', fullName: 'W08 quote delete reader',
          username: 'w08-quote-delete-reader', passwordHash: '', roleId: 'w08-quote-delete-reader-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'W08 quotation reader',
        permissions: const <String>{AppPermission.salesView},
        rememberLogin: false,
      );
      await expectLater(store.commerce.deleteSaleQuotation(quote.id), throwsStateError);
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT deleted_at FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).getSingle();
      expect(row.read<String>('deleted_at'), '');
      expect(store.commerce.saleQuotations.singleWhere((item) => item.id == quote.id).isDeleted, isFalse);
    },
  );

  test(
    'AUD-T01C-W08-QUO003-RETRY_IDEMPOTENCY repeating quotation delete produces one tombstone event',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Delete Retry Quote', items: _quoteLines);
      await store.commerce.deleteSaleQuotation(quote.id);
      await store.commerce.deleteSaleQuotation(quote.id);
      expect(await _count('SELECT COUNT(*) AS n FROM sale_quotations WHERE id = ? AND deleted_at <> \'\'', <Object>[quote.id]), 1);
      expect(
        await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = ? AND operation = 'delete'", <Object>[quote.id]),
        1,
      );
    },
  );

  test(
    'AUD-T01C-W08-QUO003-CONCURRENCY concurrent quotation deletes converge to one event',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Delete Race Quote', items: _quoteLines);
      await Future.wait<void>(<Future<void>>[
        store.commerce.deleteSaleQuotation(quote.id),
        store.commerce.deleteSaleQuotation(quote.id),
      ]);
      expect(await _count('SELECT COUNT(*) AS n FROM sale_quotations WHERE id = ? AND deleted_at <> \'\'', <Object>[quote.id]), 1);
      expect(
        await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = ? AND operation = 'delete'", <Object>[quote.id]),
        1,
      );
    },
  );

  test(
    'AUD-T01C-W08-QUO003-FAILURE_ATOMICITY failed quotation delete preserves live document',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Delete Abort Quote', items: _quoteLines);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_quotation_delete BEFORE UPDATE ON sale_quotations
        WHEN NEW.id = '${quote.id}' AND NEW.deleted_at <> OLD.deleted_at
        BEGIN SELECT RAISE(ABORT, 'injected W08 quotation delete failure'); END
      ''');
      try {
        await expectLater(store.commerce.deleteSaleQuotation(quote.id), throwsA(anything));
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_quotation_delete');
      }
      final row = await database.customSelect(
        'SELECT deleted_at FROM sale_quotations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).getSingle();
      expect(row.read<String>('deleted_at'), '');
      expect(store.commerce.saleQuotations.singleWhere((item) => item.id == quote.id).isDeleted, isFalse);
      expect(
        await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = ? AND operation = 'delete'", <Object>[quote.id]),
        0,
      );
    },
  );

  test(
    'AUD-T01C-W08-QUO003-RESTART quotation tombstone survives fresh AppStore startup',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Restart Delete Quote', items: _quoteLines);
      await store.commerce.deleteSaleQuotation(quote.id);
      await store.runtime.prepareForShutdown();
      store.dispose();
      final reopened = AppStore();
      await reopened.runtime.initialize();
      expect(await _count('SELECT COUNT(*) AS n FROM sale_quotations WHERE id = ? AND deleted_at <> \'\'', <Object>[quote.id]), 1);
      expect(reopened.commerce.saleQuotations.singleWhere((item) => item.id == quote.id).isDeleted, isTrue);
    },
  );

  test(
    'AUD-T01C-W08-QUO003-SYNC quotation delete persists one deletion payload',
    () async {
      final store = await _storeWithQuoteStock();
      final quote = await store.commerce.createSaleQuotation(customerName: 'W08 Delete Sync Quote', items: _quoteLines);
      await store.commerce.deleteSaleQuotation(quote.id);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'sale_quotation' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(quote.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('payload_json'), contains(quote.id));
    },
  );

  test(
    'AUD-T01C-W08-DLV002-INVALID_BOUNDARY marking an unknown delivery note returns argument error',
    () async {
      final store = await _storeWithQuoteStock();
      await expectLater(store.commerce.markDeliveryNoteDelivered('w08-no-delivery-note'), throwsArgumentError);
      expect(await _count("SELECT COUNT(*) AS n FROM delivery_notes WHERE id = 'w08-no-delivery-note'"), 0);
    },
  );

  test(
    'AUD-T01C-W08-DLV002-PERMISSIONS view-only role cannot mark delivery note delivered',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Deliver Permission Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-deliver-reader', fullName: 'W08 delivery reader', username: 'w08-deliver-reader',
          passwordHash: '', roleId: 'w08-deliver-reader-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'W08 delivery reader', permissions: const <String>{AppPermission.salesView}, rememberLogin: false,
      );
      await expectLater(store.commerce.markDeliveryNoteDelivered(note.id), throwsStateError);
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT status FROM delivery_notes WHERE id = ?', variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(row.read<String>('status'), 'Draft');
    },
  );

  test(
    'AUD-T01C-W08-DLV002-CONCURRENCY concurrent delivery confirmations produce one transition event',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Deliver Race Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await Future.wait<void>(<Future<void>>[
        store.commerce.markDeliveryNoteDelivered(note.id),
        store.commerce.markDeliveryNoteDelivered(note.id),
      ]);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'deliver'",
        variables: <Variable<Object>>[Variable<String>(note.id)],
      ).get();
      expect(events, hasLength(1));
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT status FROM delivery_notes WHERE id = ?', variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(row.read<String>('status'), 'Delivered');
    },
  );

  test(
    'AUD-T01C-W08-DLV002-FAILURE_ATOMICITY failed delivery transition preserves draft state',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Deliver Abort Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_delivery_transition BEFORE UPDATE ON delivery_notes
        WHEN NEW.id = '${note.id}' AND NEW.status = 'Delivered'
        BEGIN SELECT RAISE(ABORT, 'injected W08 deliver failure'); END
      ''');
      try {
        await expectLater(store.commerce.markDeliveryNoteDelivered(note.id), throwsA(anything));
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_delivery_transition');
      }
      final row = await database.customSelect(
        'SELECT status FROM delivery_notes WHERE id = ?', variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(row.read<String>('status'), 'Draft');
      expect(store.commerce.deliveryNotes.singleWhere((item) => item.id == note.id).status, 'Draft');
      expect(await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'deliver'", <Object>[note.id]), 0);
    },
  );

  test(
    'AUD-T01C-W08-DLV002-RESTART delivered note status survives new AppStore initialization',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Deliver Restart Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.commerce.markDeliveryNoteDelivered(note.id);
      await store.runtime.prepareForShutdown();
      store.dispose();
      final reopened = AppStore();
      await reopened.runtime.initialize();
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT status FROM delivery_notes WHERE id = ?', variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(row.read<String>('status'), 'Delivered');
      expect(reopened.commerce.deliveryNotes.singleWhere((item) => item.id == note.id).isDelivered, isTrue);
    },
  );

  test(
    'AUD-T01C-W08-DLV002-SYNC delivery transition writes one sync event',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Deliver Sync Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.commerce.markDeliveryNoteDelivered(note.id);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'deliver'",
        variables: <Variable<Object>>[Variable<String>(note.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('payload_json'), contains('Delivered'));
    },
  );

  test(
    'AUD-T01C-W08-DLV003-INVALID_BOUNDARY deleting unknown delivery note is a no-op',
    () async {
      final store = await _storeWithQuoteStock();
      await store.commerce.deleteDeliveryNote('w08-absent-delivery-note');
      expect(await _count("SELECT COUNT(*) AS n FROM delivery_notes WHERE id = 'w08-absent-delivery-note'"), 0);
      expect(await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = 'w08-absent-delivery-note'"), 0);
    },
  );

  test(
    'AUD-T01C-W08-DLV003-PERMISSIONS view-only role cannot delete delivery note',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delete Delivery Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w08-delivery-delete-reader', fullName: 'W08 delivery delete reader',
          username: 'w08-delivery-delete-reader', passwordHash: '', roleId: 'w08-delivery-delete-reader-role',
          extraPermissions: <String>{AppPermission.salesView},
        ),
        currentRole: 'W08 delivery reader', permissions: const <String>{AppPermission.salesView}, rememberLogin: false,
      );
      await expectLater(store.commerce.deleteDeliveryNote(note.id), throwsStateError);
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT deleted_at FROM delivery_notes WHERE id = ?', variables: <Variable<Object>>[Variable<String>(note.id)],
      ).getSingle();
      expect(row.read<String>('deleted_at'), '');
    },
  );

  test(
    'AUD-T01C-W08-DLV003-CONCURRENCY concurrent delivery deletes persist one tombstone event',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delete Delivery Race Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await Future.wait<void>(<Future<void>>[
        store.commerce.deleteDeliveryNote(note.id),
        store.commerce.deleteDeliveryNote(note.id),
      ]);
      expect(await _count('SELECT COUNT(*) AS n FROM delivery_notes WHERE id = ? AND deleted_at <> \'\'', <Object>[note.id]), 1);
      expect(await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'delete'", <Object>[note.id]), 1);
    },
  );

  test(
    'AUD-T01C-W08-DLV003-FAILURE_ATOMICITY failed delivery deletion retains live note',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delete Delivery Abort Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w08_abort_delivery_delete BEFORE UPDATE ON delivery_notes
        WHEN NEW.id = '${note.id}' AND NEW.deleted_at <> OLD.deleted_at
        BEGIN SELECT RAISE(ABORT, 'injected W08 delivery delete failure'); END
      ''');
      try {
        await expectLater(store.commerce.deleteDeliveryNote(note.id), throwsA(anything));
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w08_abort_delivery_delete');
      }
      expect(await _count('SELECT COUNT(*) AS n FROM delivery_notes WHERE id = ? AND deleted_at = \'\'', <Object>[note.id]), 1);
      expect(store.commerce.deliveryNotes.singleWhere((item) => item.id == note.id).isDeleted, isFalse);
      expect(await _count("SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'delete'", <Object>[note.id]), 0);
    },
  );

  test(
    'AUD-T01C-W08-DLV003-RESTART deleted delivery note remains tombstoned after restart',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delete Delivery Restart Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.commerce.deleteDeliveryNote(note.id);
      await store.runtime.prepareForShutdown();
      store.dispose();
      final reopened = AppStore();
      await reopened.runtime.initialize();
      expect(await _count('SELECT COUNT(*) AS n FROM delivery_notes WHERE id = ? AND deleted_at <> \'\'', <Object>[note.id]), 1);
      expect(reopened.commerce.deliveryNotes.singleWhere((item) => item.id == note.id).isDeleted, isTrue);
    },
  );

  test(
    'AUD-T01C-W08-DLV003-SYNC delivery deletion persists one tombstone payload',
    () async {
      final store = await _storeWithQuoteStock();
      final sale = await store.commerce.createSale(
        customerName: 'W08 Delete Delivery Sync Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: _quoteLines,
      );
      final note = await store.commerce.createDeliveryNoteFromSale(sale.id);
      await store.commerce.deleteDeliveryNote(note.id);
      final events = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'delivery_note' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(note.id)],
      ).get();
      expect(events, hasLength(1));
      expect(events.single.read<String>('payload_json'), contains(note.id));
    },
  );
}
