import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase.dart';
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

Future<Map<String, int>> _purchaseEffectCounts(String purchaseId) async {
  final db = SqliteMigrationManager.database!;
  Future<int> count(String sql) async {
    final row = await db.customSelect(
      sql,
      variables: <Variable<Object>>[Variable<String>(purchaseId)],
    ).getSingle();
    return (row.data['n'] as num).toInt();
  }

  return <String, int>{
    'purchase': await count(
      'SELECT COUNT(*) AS n FROM purchases WHERE id = ?',
    ),
    'items': await count(
      'SELECT COUNT(*) AS n FROM purchase_items WHERE purchase_id = ?',
    ),
    'movements': await count(
      "SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ? AND movement_type = 'purchase_receive' AND deleted_at = ''",
    ),
    'costLayers': await count(
      "SELECT COUNT(*) AS n FROM inventory_cost_layers WHERE purchase_id = ? AND deleted_at = ''",
    ),
    'journals': await count(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND deleted_at = ''",
    ),
    'supplierLedger': await count(
      "SELECT COUNT(*) AS n FROM account_transactions WHERE reference_id = ? AND transaction_type = 'purchaseInvoice' AND deleted_at = ''",
    ),
  };
}

Future<Map<String, int>> _initialPaymentEffectCounts(String purchaseId) async {
  final db = SqliteMigrationManager.database!;
  final paymentKey = '$purchaseId:initial-payment:v1';
  Future<int> count(String sql, List<Variable<Object>> variables) async {
    final row = await db.customSelect(sql, variables: variables).getSingle();
    return (row.data['n'] as num).toInt();
  }

  final voucherVariables = <Variable<Object>>[Variable<String>(paymentKey)];
  return <String, int>{
    'vouchers': await count(
      'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key = ?',
      voucherVariables,
    ),
    'allocations': await count(
      "SELECT COUNT(*) AS n FROM payment_allocations WHERE voucher_type = 'payment' AND voucher_id IN (SELECT id FROM payment_vouchers WHERE idempotency_key = ?) AND reference_type = 'purchase' AND reference_id = ? AND allocation_kind = 'allocation' AND status = 'active' AND deleted_at = ''",
      <Variable<Object>>[
        ...voucherVariables,
        Variable<String>(purchaseId),
      ],
    ),
    'paymentJournals': await count(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'payment_voucher' AND reference_id IN (SELECT id FROM payment_vouchers WHERE idempotency_key = ?) AND status = 'posted' AND deleted_at = ''",
      voucherVariables,
    ),
    'cashLedger': await count(
      "SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE idempotency_key = ? AND deleted_at = ''",
      voucherVariables,
    ),
    'accountLedger': await count(
      "SELECT COUNT(*) AS n FROM account_transactions WHERE reference_id = ? AND transaction_type = 'payment' AND deleted_at = ''",
      <Variable<Object>>[Variable<String>(purchaseId)],
    ),
    'paymentCacheEvents': await count(
      "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'payment_cache_update'",
      <Variable<Object>>[Variable<String>(purchaseId)],
    ),
  };
}

Future<void> _openPurchaseCashDrawer(AppStore store) async {
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
  final deviceId = store.sync.deviceId;
  await AccountingService.createCashLocation(
    name: 'R17 purchase payment drawer',
    type: 'cash_drawer',
    code: 'R17-PURCHASE-PAYMENT-DRAWER',
    isDefault: true,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
    createdBy: 'R17 Purchase Editor',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = 'R17-PURCHASE-PAYMENT-DRAWER' AND deleted_at = ''",
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: storeId,
    branchId: branchId,
    createdBy: 'R17 Purchase Editor',
    notes: 'R17 initial purchase payment fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: 'R17-PURCHASE-PAYMENT-DRAWER',
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'R17 Purchase Editor',
    openedByUserId: 'r17-purchase-editor',
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
  );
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
          AppPermission.productsCreate,
          AppPermission.suppliersManage,
          AppPermission.suppliersPaymentManage,
          AppPermission.cashBoxManage,
        },
      ),
      currentRole: 'r17-purchase-editor-role',
      permissions: const <String>{
        AppPermission.purchasesManage,
        AppPermission.productsCreate,
        AppPermission.suppliersManage,
        AppPermission.suppliersPaymentManage,
        AppPermission.cashBoxManage,
      },
      rememberLogin: false,
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'received purchase retry survives restart without duplicate receipt or accounting effects',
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
            receiveNow: true,
            paymentStatus: 'credit',
            paymentMethod: 'Credit',
            requestId: requestId,
          );

      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_purchase_create_outbox_failure
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'purchase' AND NEW.operation = 'create'
        BEGIN SELECT RAISE(ABORT, 'R17 purchase outbox failure after commit'); END
      ''');
      await expectLater(
        create(requestId: 'r17-purchase-create-1'),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('R17 purchase outbox failure after commit'))),
      );
      final committedDuringFailure = await db.customSelect(
        'SELECT id FROM purchases WHERE supplier_id = ? AND deleted_at = ?',
        variables: <Variable<Object>>[
          const Variable<String>('r17-purchase-supplier'),
          const Variable<String>(''),
        ],
      ).getSingle();
      final firstId = committedDuringFailure.data['id'] as String;
      final effectsDuringFailure = await _purchaseEffectCounts(firstId);
      expect(effectsDuringFailure['purchase'], 1);
      expect(effectsDuringFailure['movements'], 1);
      expect(effectsDuringFailure['journals'], 1);
      await db.customStatement('DROP TRIGGER r17_purchase_create_outbox_failure');

      final first = await create(requestId: 'r17-purchase-create-1');
      expect(first.id, firstId);
      expect(store.commerce.purchases.where((item) => item.id == first.id),
          hasLength(1));
      final firstOutbox = await _purchaseOutboxCounts(first.id);
      expect(firstOutbox['events'], 1);
      final firstEffects = await _purchaseEffectCounts(first.id);
      expect(firstEffects['purchase'], 1);
      expect(firstEffects['items'], 1);
      expect(firstEffects['movements'], 1);
      expect(firstEffects['costLayers'], 1);
      expect(firstEffects['journals'], 1);
      expect(firstEffects['supplierLedger'], 1);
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
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        requestId: 'r17-purchase-create-1',
      );
      expect(replay.id, first.id);
      expect(replay.purchaseNo, first.purchaseNo);
      expect(await _purchaseOutboxCounts(first.id), firstOutbox);
      expect(await _purchaseEffectCounts(first.id), firstEffects);
      expect(
        restarted.accounting.transactions
            .where((row) => row.id == '${first.id}-purchase-invoice'),
        hasLength(1),
      );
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
          receiveNow: true,
          paymentStatus: 'credit',
          paymentMethod: 'Credit',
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
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        requestId: 'r17-purchase-create-2',
      );
      expect(distinct.id, isNot(first.id));
      expect(distinct.purchaseNo, isNot(first.purchaseNo));
      final distinctOutbox = await _purchaseOutboxCounts(distinct.id);
      expect(distinctOutbox['events'], 1);
      expect(distinctOutbox['pending'], firstOutbox['pending']);
      expect(distinctOutbox['queue'], firstOutbox['queue']);
      final distinctEffects = await _purchaseEffectCounts(distinct.id);
      expect(distinctEffects['purchase'], 1);
      expect(distinctEffects['items'], 1);
      expect(distinctEffects['movements'], 1);
      expect(distinctEffects['costLayers'], 1);
      expect(distinctEffects['journals'], 1);
      expect(distinctEffects['supplierLedger'], 1);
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
      final replayStart =
          writerSource.indexOf('Future<Purchase> replayCommittedPurchase()');
      final replayEnd = writerSource.indexOf(
        'if (await _isCommittedCreateIntent',
        replayStart,
      );
      final replaySource = writerSource.substring(replayStart, replayEnd);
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
        contains('refreshAfterDatabaseChange(AppStore._inventoryCostLayersKey)'),
      );
      expect(writerSource, contains('_refreshAccountTransactionsFromSqlite();'));
      expect(
        replaySource.lastIndexOf('_refreshAccountTransactionsFromSqlite();'),
        greaterThan(replaySource.lastIndexOf('_settlePurchasePayment(')),
      );
      expect(writerSource, contains('return replayCommittedPurchase();'));
      expect(
        writerSource,
        contains('_saveCreateIntent(sqliteDb, intentKey, intentFingerprint)'),
      );
    },
  );

  test(
    'cash and partial initial settlements replay without duplicate payment effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _grantPurchaseAccess(store);
      await _openPurchaseCashDrawer(store);
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: 'r17-purchase-settlement-supplier',
        name: 'R17 Settlement Supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r17-purchase-settlement-product',
        code: 'R17-PURCHASE-SETTLEMENT-P',
        name: 'R17 Settlement Product',
        stock: 0,
        cost: 3,
      ));
      const items = <PurchaseItem>[
        PurchaseItem(
          productId: 'r17-purchase-settlement-product',
          productName: 'R17 Settlement Product',
          quantity: 2,
          unitCost: 3,
        ),
      ];
      Future<Purchase> createCash(AppStore target) =>
          target.commerce.createPurchase(
            supplierId: 'r17-purchase-settlement-supplier',
            supplierName: 'R17 Settlement Supplier',
            items: items,
            receiveNow: true,
            paymentStatus: 'paid',
            paymentMethod: 'Cash',
            requestId: 'r17-pur004-cash-intent',
          );
      Future<Purchase> createPartial(AppStore target) =>
          target.commerce.createPurchase(
            supplierId: 'r17-purchase-settlement-supplier',
            supplierName: 'R17 Settlement Supplier',
            items: items,
            receiveNow: true,
            paymentStatus: 'partial',
            paymentMethod: 'Bank transfer',
            paidAmount: 2,
            requestId: 'r17-pur004-partial-intent',
          );

      final cash = await createCash(store);
      expect(cash.paymentStatus, 'paid');
      final cashPaymentEffects = await _initialPaymentEffectCounts(cash.id);
      expect(cashPaymentEffects, <String, int>{
        'vouchers': 1,
        'allocations': 1,
        'paymentJournals': 1,
        'cashLedger': 1,
        'accountLedger': 1,
        'paymentCacheEvents': 1,
      });

      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r17_partial_initial_payment_failure
        BEFORE INSERT ON payment_vouchers
        WHEN NEW.amount = 2 AND NEW.payment_method = 'Bank transfer'
        BEGIN SELECT RAISE(ABORT, 'R17 partial initial payment failure'); END
      ''');
      await expectLater(
        createPartial(store),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('R17 partial initial payment failure'))),
      );
      final partialRow = await db.customSelect(
        "SELECT id FROM purchases WHERE supplier_id = ? AND id <> ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          const Variable<String>('r17-purchase-settlement-supplier'),
          Variable<String>(cash.id),
        ],
      ).getSingle();
      final partialId = partialRow.read<String>('id');
      expect(await _initialPaymentEffectCounts(partialId), <String, int>{
        'vouchers': 0,
        'allocations': 0,
        'paymentJournals': 0,
        'cashLedger': 0,
        'accountLedger': 0,
        'paymentCacheEvents': 0,
      });
      await db.customStatement(
        'DROP TRIGGER r17_partial_initial_payment_failure',
      );

      final restarted = await _reopenPurchaseStore();
      await _grantPurchaseAccess(restarted);
      final cashReplay = await createCash(restarted);
      expect(cashReplay.id, cash.id);
      expect(await _initialPaymentEffectCounts(cash.id), cashPaymentEffects);
      final partial = await createPartial(restarted);
      expect(partial.id, partialId);
      expect(partial.paymentStatus, 'partial');
      expect(partial.paidAmount, 2);
      final partialPaymentEffects =
          await _initialPaymentEffectCounts(partial.id);
      expect(partialPaymentEffects, <String, int>{
        'vouchers': 1,
        'allocations': 1,
        'paymentJournals': 1,
        'cashLedger': 0,
        'accountLedger': 1,
        'paymentCacheEvents': 1,
      });
      final partialReplay = await createPartial(restarted);
      expect(partialReplay.id, partial.id);
      expect(
        await _initialPaymentEffectCounts(partial.id),
        partialPaymentEffects,
      );
      expect(partial.id, isNot(cash.id));
      expect(
        (await SqliteMigrationManager.database!.customSelect(
          'SELECT COUNT(*) AS n FROM payment_vouchers WHERE idempotency_key IN (?, ?)',
          variables: <Variable<Object>>[
            Variable<String>('${cash.id}:initial-payment:v1'),
            Variable<String>('${partial.id}:initial-payment:v1'),
          ],
        ).getSingle())
            .read<int>('n'),
        2,
      );
      expect(
        _source('lib/features/purchases/purchase_workstation_page.dart'),
        contains('requestId: requestId,'),
      );
      expect(
        _source('lib/features/purchases/purchases_page_dialog_actions_02.dart'),
        contains('requestId: requestId'),
      );
    },
  );
}
