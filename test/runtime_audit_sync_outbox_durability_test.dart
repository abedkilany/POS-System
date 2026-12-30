import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/tax_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _firstProduct = 'audit-outbox-first';
const _secondProduct = 'audit-outbox-second';

Future<Purchase> _receive(
  AppStore store,
  List<PurchaseItem> items,
) =>
    store.commerce.createPurchase(
      supplierId: 'audit-outbox-supplier',
      supplierName: 'Audit outbox supplier',
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
      items: items,
    );

Future<List<QueryRow>> _receiptEvents(String purchaseId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT m.id AS movement_id, m.product_id, m.quantity, m.unit_cost,
             e.id AS event_id, e.sequence, e.store_epoch, e.is_synced,
             p.event_id AS pending_event_id, p.sequence AS pending_sequence,
             q.change_id AS queue_event_id, q.status AS queue_status,
             q.target AS queue_target
      FROM stock_movements m
      LEFT JOIN sync_events e ON e.entity_id = m.id
        AND e.entity_type = 'stock_movement'
        AND e.store_id = m.store_id AND e.branch_id = m.branch_id
      LEFT JOIN pending_sync_changes p ON p.event_id = e.id
      LEFT JOIN sync_queue q ON q.change_id = e.id
      WHERE m.reference_id = ? AND m.movement_type = 'purchase_receive'
        AND m.deleted_at = ''
      ORDER BY m.product_id, m.id
      ''',
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).get();

Future<List<QueryRow>> _productEvents(String productId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT id, operation, sequence, payload_json FROM sync_events
      WHERE entity_type = 'product' AND entity_id = ?
      ORDER BY sequence, id
      ''',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).get();

Future<QueryRow> _payablePosting(String purchaseId) =>
    SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COUNT(*) AS line_count,
             COUNT(DISTINCT je.id) AS journal_count,
             SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.reference_type = 'purchase' AND je.reference_id = ?
        AND je.status = 'posted' AND je.deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle();

const _firstLine = PurchaseItem(
  productId: _firstProduct,
  productName: 'Audit outbox first',
  quantity: 2,
  unitCost: 4,
);
const _secondLine = PurchaseItem(
  productId: _secondProduct,
  productName: 'Audit outbox second',
  quantity: 3,
  unitCost: 5,
);

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'stock receipt batches and catalog events share strictly increasing host sequences',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      expect(store.runtime.identity.isHost, isTrue);
      for (final id in [_firstProduct, _secondProduct]) {
        await store.catalog.addOrUpdateProduct(
          support
              .phase5Product(id: id, code: id, stock: 0)
              .copyWith(taxProfileId: TaxProfile.exemptId),
        );
      }

      final first = await _receive(store, const [_firstLine, _secondLine]);
      final firstEvents = await _receiptEvents(first.id);
      expect(firstEvents, hasLength(2));
      expect(
        firstEvents.map((row) => row.read<String>('product_id')),
        [_firstProduct, _secondProduct],
      );
      final firstIds =
          firstEvents.map((row) => row.read<String>('event_id')).toSet();
      expect(firstIds, hasLength(2));
      expect(
        firstEvents.map((row) =>
            (row.read<double>('quantity'), row.read<double>('unit_cost'))),
        [(2.0, 4.0), (3.0, 5.0)],
      );
      final firstSequences =
          firstEvents.map((row) => row.read<int>('sequence')).toList();
      expect(firstSequences.first, greaterThan(0));
      expect(firstSequences.last, greaterThan(firstSequences.first));

      final controlProduct = support.phase5Product(
        id: 'audit-outbox-cursor-control',
        code: 'AUD-OUTBOX-CONTROL',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(controlProduct);
      final controlEvents = await _productEvents(controlProduct.id);
      expect(controlEvents, hasLength(1));

      final second = await _receive(store, const [_firstLine]);
      final secondEvents = await _receiptEvents(second.id);
      expect(secondEvents, hasLength(1));
      expect(secondEvents.single.read<double>('quantity'), 2);
      expect(secondEvents.single.read<double>('unit_cost'), 4);
      final allNewIds = {
        controlEvents.single.read<String>('id'),
        secondEvents.single.read<String>('event_id'),
      };
      final cursor = firstSequences.last;
      final resumed = await db.customSelect(
        '''
        SELECT id, sequence FROM sync_events
        WHERE store_id = ? AND store_epoch = ? AND sequence > ?
        ORDER BY sequence, id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.storeId),
          Variable<int>(store.runtime.identity.storeEpoch),
          Variable<int>(cursor),
        ],
      ).get();
      final sequences = [
        ...firstSequences,
        controlEvents.single.read<int>('sequence'),
        secondEvents.single.read<int>('sequence'),
      ];
      expect(await store.inventory.totalStockFromSqlite(_firstProduct), 4);
      expect(await store.inventory.totalStockFromSqlite(_secondProduct), 3);
      expect((await _payablePosting(first.id)).read<double>('credit'), 23);
      expect((await _payablePosting(second.id)).read<double>('credit'), 8);
      expect(
        {
          'unique sequence count': sequences.toSet().length,
          'catalog event advances cursor': sequences[2] > sequences[1],
          'next stock event follows catalog': sequences[3] > sequences[2],
          'new events above prior cursor': resumed
              .map((row) => row.read<String>('id'))
              .where(allNewIds.contains)
              .toSet(),
        },
        {
          'unique sequence count': 4,
          'catalog event advances cursor': true,
          'next stock event follows catalog': true,
          'new events above prior cursor': allNewIds,
        },
      );
    },
  );

  test(
    'same-store recovery keeps committed stock events during its full save',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final identity = store.runtime.identity;
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(id: _firstProduct, code: _firstProduct, stock: 0)
            .copyWith(taxProfileId: TaxProfile.exemptId),
      );
      final purchase = await _receive(store, const [_firstLine]);
      final before = await _receiptEvents(purchase.id);
      expect(before, hasLength(1));
      expect(before.single.read<String>('event_id'), isNotEmpty);
      expect(before.single.read<double>('quantity'), 2);
      expect(before.single.read<double>('unit_cost'), 4);
      final journalBefore = await _payablePosting(purchase.id);
      expect(journalBefore.data, {
        'line_count': 2,
        'journal_count': 1,
        'debit': 8.0,
        'credit': 8.0,
      });

      // Same disposable identity and local-only transport. This invokes the
      // full-save path without a server, snapshot replacement or queue ACK.
      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: identity.storeId,
        branchId: identity.branchId,
        storeName: 'Phase 5 Store',
        username: 'owner',
        password: 'OwnerPass123',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
      );

      final after = await _receiptEvents(purchase.id);
      final journalAfter = await _payablePosting(purchase.id);
      expect(await store.inventory.totalStockFromSqlite(_firstProduct), 2);
      expect(journalAfter.data, journalBefore.data);
      expect(
        after.map((row) => row.data).toList(),
        before.map((row) => row.data).toList(),
        reason: 'The full save is not an event acknowledgement or stock reversal.',
      );
    },
  );

  test(
    'AUD-T01C-R17-A02-PRD001-FA-01 product create rolls back cache, SQLite, and outbox on event failure and retries once',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final db = SqliteMigrationManager.database!;
      final first = support.phase5Product(
        id: 'audit-outbox-failed-product',
        code: 'AUD-OUTBOX-FAILED',
        stock: 0,
      );

      Future<Map<String, int>> scopedDurableCounts() async {
        Future<int> count(String sql) async => db.customSelect(
              sql,
              variables: <Variable<Object>>[
                Variable<String>(first.id),
              ],
            ).getSingle().then((row) => row.read<int>('count'));
        return <String, int>{
          'product': await count(
            "SELECT COUNT(*) AS count FROM products WHERE id = ? AND deleted_at = ''",
          ),
          'price': await count(
            'SELECT COUNT(*) AS count FROM product_prices WHERE product_id = ?',
          ),
          'cost': await count(
            'SELECT COUNT(*) AS count FROM product_costs WHERE product_id = ?',
          ),
          'event': await count(
            "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'product' AND entity_id = ?",
          ),
          'pending': await count('''
            SELECT COUNT(*) AS count FROM pending_sync_changes p
            JOIN sync_events e ON e.id = p.event_id
            WHERE e.entity_type = 'product' AND e.entity_id = ?
          '''),
          'queue': await count('''
            SELECT COUNT(*) AS count FROM sync_queue q
            JOIN sync_events e ON e.id = q.change_id
            WHERE e.entity_type = 'product' AND e.entity_id = ?
          '''),
        };
      }

      final durableBefore = await scopedDurableCounts();
      final cachedBefore = store.catalog.products
          .where((item) => item.id == first.id)
          .map((item) => item.toJson())
          .toList(growable: false);
      expect(durableBefore.values.every((count) => count == 0), isTrue);
      expect(cachedBefore, isEmpty);

      await db.customStatement('''
        CREATE TEMP TRIGGER audit_product_event_failure
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'product' AND NEW.entity_id = '${first.id}'
        BEGIN SELECT RAISE(ABORT, 'audit product event write failure'); END
        ''');
      try {
        await expectLater(
          store.catalog.addOrUpdateProduct(first),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('audit product event write failure'))),
        );
      } finally {
        await db.customStatement('DROP TRIGGER audit_product_event_failure');
      }

      Future<QueryRow?> persistedProduct(String id) => db.customSelect(
            "SELECT name, code FROM products WHERE id = ? AND deleted_at = ''",
            variables: <Variable<Object>>[Variable<String>(id)],
          ).getSingleOrNull();

      expect(await _productEvents(first.id), isEmpty);
      expect(await scopedDurableCounts(), durableBefore);
      expect(await persistedProduct(first.id), isNull);
      expect(store.catalog.products.any((item) => item.id == first.id), isFalse);

      await store.catalog.addOrUpdateProduct(first);
      final retriedProduct = await persistedProduct(first.id);
      expect(retriedProduct?.data, {'name': first.name, 'code': first.code});
      final retriedEvents = await _productEvents(first.id);
      expect(retriedEvents, hasLength(1));
      expect(retriedEvents.single.read<String>('operation'), 'create');
      final pendingRow = await db.customSelect(
        'SELECT COUNT(*) AS count FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(retriedEvents.single.read<String>('id')),
        ],
      ).getSingle();
      expect(
        pendingRow.read<int>('count'),
        retriedEvents.single.read<int>('is_synced') == 1 ? 0 : 1,
      );
      final payload = jsonDecode(
        retriedEvents.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect((payload['id'], payload['name'], payload['code']),
          (first.id, first.name, first.code));
      expect(store.catalog.products.singleWhere((item) => item.id == first.id).code,
          first.code);
      expect(await _productEvents(first.id), hasLength(1));
      expect(await store.inventory.totalStockFromSqlite(first.id), 0);
      expect((await scopedDurableCounts())['product'], 1);
      expect((await scopedDurableCounts())['event'], 1);
    },
  );

  test(
    'AUD-T01C-R17-A02-PRD001-RI-01 stable create request replays once and a separate update remains intentional',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final db = SqliteMigrationManager.database!;
      final product = support.phase5Product(
        id: 'audit-product-create-intent',
        code: 'AUD-PRODUCT-INTENT',
        stock: 0,
      );
      const requestId = 'audit-product-create-intent-request';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-product-creator',
          fullName: 'Audit product creator',
          username: 'audit-product-creator',
          passwordHash: '',
          roleId: 'audit-create-only',
          extraPermissions: <String>{AppPermission.productsCreate},
        ),
        currentRole: 'audit-create-only',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await store.catalog.addOrUpdateProduct(product, requestId: requestId);
      final committed = store.catalog.products.singleWhere(
        (item) => item.id == product.id,
      );
      final initialEvents = await _productEvents(product.id);
      expect(initialEvents, hasLength(1));
      expect(initialEvents.single.read<String>('operation'), 'create');

      await store.catalog.addOrUpdateProduct(product, requestId: requestId);
      final replayed = store.catalog.products.singleWhere(
        (item) => item.id == product.id,
      );
      expect(replayed.version, committed.version);
      expect(await _productEvents(product.id), hasLength(1));

      await expectLater(
        store.catalog.addOrUpdateProduct(
          product.copyWith(name: 'Changed payload under same request'),
          requestId: requestId,
        ),
        throwsStateError,
      );
      expect(
        store.catalog.products.singleWhere((item) => item.id == product.id).name,
        product.name,
      );
      expect(await _productEvents(product.id), hasLength(1));

      await expectLater(
        store.catalog.addOrUpdateProduct(
          product.copyWith(name: 'Edit without edit permission'),
        ),
        throwsStateError,
      );
      expect(await _productEvents(product.id), hasLength(1));

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-product-editor',
          fullName: 'Audit product editor',
          username: 'audit-product-editor',
          passwordHash: '',
          roleId: 'audit-edit-only',
          extraPermissions: <String>{AppPermission.productsEdit},
        ),
        currentRole: 'audit-edit-only',
        permissions: const <String>{},
        rememberLogin: false,
      );
      await store.catalog.addOrUpdateProduct(
        product.copyWith(name: 'Intentional product edit'),
      );
      final updated = store.catalog.products.singleWhere(
        (item) => item.id == product.id,
      );
      final events = await _productEvents(product.id);
      expect(updated.name, 'Intentional product edit');
      expect(updated.version, committed.version + 1);
      expect(events, hasLength(2));
      expect(events.map((row) => row.read<String>('operation')).toList(),
          ['create', 'update']);
      final row = await db.customSelect(
        'SELECT name, version FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(row.read<String>('name'), 'Intentional product edit');
      expect(row.read<int>('version'), updated.version);
    },
  );
}
