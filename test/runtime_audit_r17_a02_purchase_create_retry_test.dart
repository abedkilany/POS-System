import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Future<Map<String, int>> _purchaseOutboxCounts(String purchaseId) async {
  final db = SqliteMigrationManager.database!;
  final events = await db.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events '
    "WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'create'",
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).getSingle();
  final pending = await db.customSelect(
    'SELECT COUNT(*) AS n FROM pending_sync_changes '
    "WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'create'",
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).getSingle();
  final queue = await db.customSelect(
    'SELECT COUNT(*) AS n FROM sync_queue q '
    'JOIN sync_events e ON e.id = q.change_id '
    "WHERE e.entity_type = 'purchase' AND e.entity_id = ? "
    "AND e.operation = 'create'",
    variables: <Variable<Object>>[Variable<String>(purchaseId)],
  ).getSingle();
  return <String, int>{
    'events': (events.data['n'] as num).toInt(),
    'pending': (pending.data['n'] as num).toInt(),
    'queue': (queue.data['n'] as num).toInt(),
  };
}

Future<AppStore> _reopenPurchaseStore() async {
  await support.shutdownPhase5SqliteStoreForTesting();
  final reopened =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  final db = SqliteMigrationManager.database;
  if (!reopened.sqliteFoundationReady || db == null) {
    throw StateError('The isolated purchase database did not reopen.');
  }
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  await LocalDatabaseService.initialize();
  final store = AppStore();
  addTearDown(() async {
    await store.runtime.prepareForShutdown();
    store.dispose();
    await LocalDatabaseService.resetForTesting();
  });
  await store.runtime.initialize(hydrateHeavyData: false);
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

Future<void> _grantPurchaseAccess(AppStore store) =>
    store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'r17-purchase-editor',
        fullName: 'R17 Purchase Editor',
        username: 'r17-purchase-editor',
        passwordHash: '',
        roleId: 'r17-purchase-editor-role',
        extraPermissions: <String>{
          AppPermission.purchasesManage,
          AppPermission.suppliersManage,
        },
      ),
      currentRole: 'r17-purchase-editor-role',
      permissions: const <String>{
        AppPermission.purchasesManage,
        AppPermission.suppliersManage,
      },
      rememberLogin: false,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'purchase create request survives restart, rejects mismatched replay, and distinguishes new intent',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _grantPurchaseAccess(store);
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: 'r17-purchase-supplier',
        name: 'R17 Supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r17-purchase-product',
        code: 'R17-PURCHASE-P',
        name: 'R17 Purchase Product',
        stock: 0,
        cost: 3,
      ));
      final item = const PurchaseItem(
        productId: 'r17-purchase-product',
        productName: 'R17 Purchase Product',
        quantity: 2,
        unitCost: 3,
      );
      Future<Purchase> create({
        required String requestId,
        double quantity = 2,
      }) =>
          store.commerce.createPurchase(
            supplierId: 'r17-purchase-supplier',
            supplierName: 'R17 Supplier',
            items: <PurchaseItem>[item.copyWith(quantity: quantity)],
            receiveNow: false,
            paymentStatus: 'credit',
            requestId: requestId,
          );

      final first = await create(requestId: 'r17-purchase-create-1');
      final firstOutbox = await _purchaseOutboxCounts(first.id);
      expect(firstOutbox['events'], 1);
      final restarted = await _reopenPurchaseStore();
      await _grantPurchaseAccess(restarted);
      final replay = await restarted.commerce.createPurchase(
        supplierId: 'r17-purchase-supplier',
        supplierName: 'R17 Supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'r17-purchase-product',
            productName: 'R17 Purchase Product',
            quantity: 2,
            unitCost: 3,
          ),
        ],
        receiveNow: false,
        paymentStatus: 'credit',
        requestId: 'r17-purchase-create-1',
      );
      expect(replay.id, first.id);
      expect(replay.purchaseNo, first.purchaseNo);
      expect(await _purchaseOutboxCounts(first.id), firstOutbox);
      await expectLater(
        restarted.commerce.createPurchase(
          supplierId: 'r17-purchase-supplier',
          supplierName: 'R17 Supplier',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'r17-purchase-product',
              productName: 'R17 Purchase Product',
              quantity: 4,
              unitCost: 3,
            ),
          ],
          receiveNow: false,
          paymentStatus: 'credit',
          requestId: 'r17-purchase-create-1',
        ),
        throwsStateError,
      );
      final distinct = await restarted.commerce.createPurchase(
        supplierId: 'r17-purchase-supplier',
        supplierName: 'R17 Supplier',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'r17-purchase-product',
            productName: 'R17 Purchase Product',
            quantity: 4,
            unitCost: 3,
          ),
        ],
        receiveNow: false,
        paymentStatus: 'credit',
        requestId: 'r17-purchase-create-2',
      );
      expect(distinct.id, isNot(first.id));
      expect(distinct.purchaseNo, isNot(first.purchaseNo));
      final distinctOutbox = await _purchaseOutboxCounts(distinct.id);
      expect(distinctOutbox['events'], 1);
      expect(distinctOutbox['pending'], firstOutbox['pending']);
      expect(distinctOutbox['queue'], firstOutbox['queue']);
      final durableCount = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM purchases WHERE id IN (?, ?)',
        variables: <Variable<Object>>[
          Variable<String>(first.id),
          Variable<String>(distinct.id),
        ],
      ).getSingle();
      expect((durableCount.data['n'] as num).toInt(), 2);

      final workstationSource =
          _source('lib/features/purchases/purchase_workstation_page.dart');
      final dialogSource = _source(
        'lib/features/purchases/purchases_page_dialog_actions_02.dart',
      );
      final writerSource = _source('lib/data/app_store_purchases_create.dart');
      expect(workstationSource, contains('requestId: requestId,'));
      expect(
        workstationSource,
        contains(r'pending_purchase_create_v1_workstation_${identity.storeId}_'),
      );
      expect(workstationSource, contains('storedFingerprint == fingerprint'));
      expect(dialogSource, contains('requestId: requestId'));
      expect(writerSource, contains("_createIntentKey('purchase', requestId)"));
      expect(
        writerSource,
        contains('_saveCreateIntent(sqliteDb, intentKey, intentFingerprint)'),
      );
    },
  );
}
