import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/payment_allocation.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _drawerCode = 'AUD-R06-RETURN-REFUND';

Future<void> _openRefundDrawer(AppStore store) async {
  final storeId = store.runtime.identity.storeId;
  final branchId = store.runtime.identity.branchId;
  final deviceId = store.sync.deviceId;
  await AccountingService.createCashLocation(
    name: 'Audit purchase-return refund drawer',
    type: 'cash_drawer',
    code: _drawerCode,
    isDefault: true,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
    createdBy: 'Audit owner',
  );
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = '' LIMIT 1",
    variables: const <Variable<Object>>[
      Variable<String>(_drawerCode),
    ],
  ).getSingle();
  final drawerId = row.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: drawerId,
    amount: 100,
    storeId: storeId,
    branchId: branchId,
    createdBy: 'Audit owner',
    notes: 'Disposable R06 refund fixture',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: _drawerCode,
    openingBalance: 100,
    cashLocationId: drawerId,
    openedBy: 'Audit owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: storeId,
    branchId: branchId,
    deviceId: deviceId,
  );
}

Future<Purchase> _createPurchaseReturn(AppStore store) async {
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-r06-product',
      code: 'AUD-R06',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
  final purchase = await store.commerce.createPurchase(
    supplierId: 'audit-r06-supplier',
    supplierName: 'Audit supplier',
    receiveNow: true,
    paymentStatus: 'credit',
    paymentMethod: 'Credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-r06-product',
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
  );
  final authorized = await store.security.authorizeSensitiveAction(
    action: SensitiveAction.purchaseReverse,
    password: 'OwnerPass123',
  );
  expect(authorized, isTrue);
  return store.commerce.createPurchaseReturn(
    sourcePurchaseId: purchase.id,
    items: <PurchaseItem>[
      PurchaseItem(
        sourceLineId: purchase.items.single.lineId,
        productId: 'audit-r06-product',
        productName: 'Coffee',
        quantity: 10,
        unitCost: 4,
      ),
    ],
    reason: 'Disposable supplier return refund fixture',
  );
}

Future<double> _refundTotal(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COALESCE(SUM(amount), 0) AS total
    FROM cash_ledger_transactions
    WHERE type = 'supplier_refund'
      AND direction = 'in'
      AND reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND reversal_of_id = ''
      AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).getSingle();
  return (row.data['total'] as num? ?? 0).toDouble();
}

Future<List<Map<String, Object?>>> _refundRows(String returnId) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT id, amount, idempotency_key, reference_id
    FROM cash_ledger_transactions
    WHERE type = 'supplier_refund'
      AND direction = 'in'
      AND reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND reversal_of_id = ''
      AND deleted_at = ''
    ORDER BY id
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

Future<int> _refundJournalCount(String returnId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
    SELECT COUNT(*) AS n
    FROM journal_entries
    WHERE reference_type = 'purchase_return_refund'
      AND reference_id LIKE ?
      AND status = 'posted'
      AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[
      Variable<String>('$returnId:%'),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'supplier refund accounting failure rolls back cash and permits same-key retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r06-refund-atomic-product',
          code: 'AUD-R06-ATOMIC',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r06-atomic-supplier',
        supplierName: 'Audit atomic-refund supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-r06-refund-atomic-product',
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final cashContext = await database.customSelect(
        '''
        SELECT l.id AS location_id, s.id AS session_id
        FROM cash_locations l
        INNER JOIN cash_drawer_sessions s ON s.cash_location_id = l.id
        WHERE l.code = ? AND l.deleted_at = '' AND l.is_active = 1
          AND s.status = 'open'
        LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(_drawerCode),
        ],
      ).getSingle();
      await PaymentVoucherService(database).createPayment(
        id: 'audit-r06-atomic-payment',
        voucherNo: 'PV-AUD-R06-ATOMIC',
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: 60,
        paymentMethod: 'Cash',
        cashLocationId: cashContext.read<String>('location_id'),
        cashDrawerSessionId: cashContext.read<String>('session_id'),
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: purchase.id,
            referenceNumber: purchase.purchaseNo,
            amount: 40,
            referenceAmount: 40,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
        notes: 'R06 supplier-refund atomicity fixture',
        createdBy: 'Audit owner',
        createdByUserId: store.security.activeUser!.id,
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'audit-r06-atomic-payment',
        date: DateTime.now().toUtc(),
      );
      final sessionId = cashContext.read<String>('session_id');
      expect(
        await PaymentVoucherService(database).refundableCashForPurchase(
          purchase.id,
          maxRefundAmount: 20,
        ),
        20,
      );
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        40,
      );

      Future<int> count(String sql, List<Variable<Object>> variables) async {
        final row = await database.customSelect(
          sql,
          variables: variables,
        ).getSingle();
        return (row.data['count'] as num).toInt();
      }

      final refundLedgerSql = '''
        SELECT COUNT(*) AS count
        FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND direction = 'in'
          AND reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND reversal_of_id = ''
          AND deleted_at = ''
      ''';
      final refundJournalSql = '''
        SELECT COUNT(*) AS count
        FROM journal_entries
        WHERE reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND status = 'posted'
          AND deleted_at = ''
      ''';
      final supplierMovementSql = '''
        SELECT COUNT(*) AS count
        FROM account_transactions
        WHERE transaction_type = 'paymentReversal'
          AND reference_id = ? AND deleted_at = ''
      ''';
      final purchasePattern = <Variable<Object>>[
        Variable<String>('${purchase.id}:%'),
      ];
      final supplierReference = <Variable<Object>>[
        Variable<String>(purchase.id),
      ];

      final owner = store.security.activeUser!;
      const readerGrants = <String>{
        AppPermission.suppliersView,
        AppPermission.cashBoxManage,
      };
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-r06-refund-reader',
          fullName: 'Refund reader',
          username: 'audit-r06-refund-reader',
          passwordHash: '',
          roleId: 'audit-r06-refund-reader-role',
          extraPermissions: readerGrants,
        ),
        currentRole: 'Refund reader',
        permissions: readerGrants,
        rememberLogin: false,
      );
      try {
        expect(store.security.hasPermission(AppPermission.suppliersView), isTrue);
        expect(store.security.hasPermission(AppPermission.cashBoxManage), isTrue);
        expect(store.security.hasPermission(AppPermission.suppliersPaymentManage), isFalse);
        await expectLater(
          store.commerce.refundPurchaseCash(
            purchaseId: purchase.id,
            amount: 20,
            idempotencyKey: 'audit-r06-no-supplier-payment-permission',
          ),
          throwsStateError,
        );
        expect(await count(refundLedgerSql, purchasePattern), 0);
        expect(await count(refundJournalSql, purchasePattern), 0);
        expect(await count(supplierMovementSql, supplierReference), 0);
        expect(await AccountingService.calculateCashDrawerExpectedCash(sessionId), 40);
      } finally {
        await store.security.applySessionUser(
          activeUser: owner,
          currentRole: 'Admin',
          permissions: const <String>{},
          rememberLogin: false,
        );
      }
      expect(store.security.hasPermission(AppPermission.suppliersPaymentManage), isTrue);

      await database.customStatement('''
        CREATE TEMP TRIGGER audit_fail_supplier_refund_account_ledger
        BEFORE INSERT ON account_transactions
        WHEN NEW.transaction_type = 'paymentReversal'
        BEGIN SELECT RAISE(ABORT, 'audit injected supplier refund failure'); END
      ''');
      try {
        await expectLater(
          store.commerce.refundPurchaseCash(
            purchaseId: purchase.id,
            amount: 20,
            idempotencyKey: 'r06-supplier-refund-atomic',
            date: DateTime.utc(2026, 12, 20),
          ),
          throwsA(anything),
        );
        expect(await count(refundLedgerSql, purchasePattern), 0);
        expect(await count(refundJournalSql, purchasePattern), 0);
        expect(await count(supplierMovementSql, supplierReference), 0);
        expect(
          await AccountingService.calculateCashDrawerExpectedCash(sessionId),
          40,
        );
        expect(
          await PaymentVoucherService(database).refundableCashForPurchase(
            purchase.id,
            maxRefundAmount: 20,
          ),
          20,
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER audit_fail_supplier_refund_account_ledger',
        );
      }

      expect(
        await store.commerce.refundPurchaseCash(
          purchaseId: purchase.id,
          amount: 20,
          idempotencyKey: 'r06-supplier-refund-atomic',
          date: DateTime.utc(2026, 12, 20),
        ),
        20,
      );
      expect(await count(refundLedgerSql, purchasePattern), 1);
      expect(await count(refundJournalSql, purchasePattern), 1);
      expect(await count(supplierMovementSql, supplierReference), 1);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        60,
      );
      final postedJournal = await database.customSelect(
        '''
        SELECT COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'purchase_refund'
          AND je.reference_id LIKE ? AND je.status = 'posted'
          AND je.deleted_at = ''
        ''',
        variables: purchasePattern,
      ).getSingle();
      expect((postedJournal.data['debit'] as num).toDouble(), 20);
      expect((postedJournal.data['credit'] as num).toDouble(), 20);
    },
  );

  test(
    'cancelled purchase refund returns supplier cash through one balanced journal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r06-cancelled-refund-product',
          code: 'AUD-R06-CANCELLED-REFUND',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r06-cancelled-supplier',
        supplierName: 'Audit cancelled-refund supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-r06-cancelled-refund-product',
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final cashContext = await database.customSelect(
        '''
        SELECT l.id AS location_id, s.id AS session_id
        FROM cash_locations l
        INNER JOIN cash_drawer_sessions s ON s.cash_location_id = l.id
        WHERE l.code = ? AND l.deleted_at = '' AND l.is_active = 1
          AND s.status = 'open'
        LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(_drawerCode),
        ],
      ).getSingle();
      await PaymentVoucherService(database).createPayment(
        id: 'audit-r06-cancelled-payment',
        voucherNo: 'PV-AUD-R06-CANCELLED',
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: 40,
        paymentMethod: 'Cash',
        cashLocationId: cashContext.read<String>('location_id'),
        cashDrawerSessionId: cashContext.read<String>('session_id'),
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: purchase.id,
            referenceNumber: purchase.purchaseNo,
            amount: 40,
            referenceAmount: 40,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
        notes: 'R06 cancelled-purchase refund fixture',
        createdBy: 'Audit owner',
        createdByUserId: store.security.activeUser!.id,
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'audit-r06-cancelled-payment',
        date: DateTime.now().toUtc(),
      );
      final authorized = await store.security.authorizeSensitiveAction(
        action: SensitiveAction.purchaseReverse,
        password: 'OwnerPass123',
      );
      expect(authorized, isTrue);
      await store.commerce.cancelPurchase(
        purchase.id,
        reason: 'Disposable R06 cancelled-purchase refund fixture',
      );

      final cancelledPurchase = await database.customSelect(
        'SELECT status FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      expect(cancelledPurchase.data['status'], 'Cancelled');
      expect(
        await PaymentVoucherService(database).refundableCashForPurchase(
          purchase.id,
        ),
        40,
      );

      final refunded = await store.commerce.refundPurchaseCash(
        purchaseId: purchase.id,
        amount: 40,
        idempotencyKey: 'r06-cancelled-purchase-refund',
        date: DateTime.now().toUtc(),
      );
      expect(refunded, 40);
      final refundRows = await database.customSelect(
        '''
        SELECT amount, idempotency_key
        FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND direction = 'in'
          AND reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND reversal_of_id = ''
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).get();
      expect(refundRows, hasLength(1));
      expect((refundRows.single.data['amount'] as num).toDouble(), 40);
      expect(
        refundRows.single.data['idempotency_key'],
        'purchase_refund:${purchase.id}:r06-cancelled-purchase-refund',
      );
      final journal = await database.customSelect(
        '''
        SELECT COUNT(DISTINCT je.id) AS count,
               COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'purchase_refund'
          AND je.reference_id LIKE ? AND je.status = 'posted'
          AND je.deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).getSingle();
      expect((journal.data['count'] as num).toInt(), 1);
      expect((journal.data['debit'] as num).toDouble(), 40);
      expect((journal.data['credit'] as num).toDouble(), 40);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(
          cashContext.read<String>('session_id'),
        ),
        100,
      );
    },
  );

  test(
    'non-cash supplier payment cannot create a cash refund entitlement',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r06-noncash-refund-product',
          code: 'AUD-R06-NONCASH',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r06-noncash-supplier',
        supplierName: 'Audit non-cash refund supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-r06-noncash-refund-product',
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final payment = await PaymentVoucherService(database).createPayment(
        id: 'audit-r06-bank-payment',
        voucherNo: 'PV-AUD-R06-NONCASH',
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: 60,
        paymentMethod: 'Bank Transfer',
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: purchase.id,
            referenceNumber: purchase.purchaseNo,
            amount: 40,
            referenceAmount: 40,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
        notes: 'R06 non-cash supplier-refund fixture',
        createdBy: 'Audit owner',
        createdByUserId: store.security.activeUser!.id,
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'audit-r06-bank-payment',
        date: DateTime.now().toUtc(),
      );
      expect(payment.unallocatedAmount, 20);
      expect(
        await PaymentVoucherService(database).refundableCashForPurchase(
          purchase.id,
        ),
        0,
      );

      expect(
        await store.commerce.refundPurchaseCash(
          purchaseId: purchase.id,
          amount: 20,
          idempotencyKey: 'r06-noncash-must-not-refund-cash',
          date: DateTime.now().toUtc(),
        ),
        0,
      );
      final cashRefunds = await database.customSelect(
        '''
        SELECT id FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND direction = 'in'
          AND reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND reversal_of_id = ''
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).get();
      expect(cashRefunds, isEmpty);
      final refundJournals = await database.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND status = 'posted'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).get();
      expect(refundJournals, isEmpty);
    },
  );

  test(
    'purchase-return refund replay returns its original amount after entitlement is used',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);
      const refundKey = 'r06-return-refund-replay';

      final refundable =
          await store.commerce.refundablePurchaseReturnCashAmount(returned.id);
      expect(refundable, 40);
      final first = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 20),
      );
      final retry = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 20),
      );
      final rows = await _refundRows(returned.id);

      expect(first, 40);
      expect(retry, 40);
      expect(rows, hasLength(1));
      expect(await _refundTotal(returned.id), 40);
      expect(await _refundJournalCount(returned.id), 1);
    },
  );

  test(
    'concurrent purchase-return refunds cannot spend the same entitlement twice',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);

      Future<Object> refund(String key) async {
        try {
          return await store.commerce.refundPurchaseReturnCash(
            purchaseReturnId: returned.id,
            amount: 40,
            idempotencyKey: key,
            date: DateTime.utc(2026, 12, 20),
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object>(<Future<Object>>[
        refund('r06-return-refund-concurrent-a'),
        refund('r06-return-refund-concurrent-b'),
      ]);
      final positiveResults = results.whereType<double>().where((x) => x > 0);
      final rows = await _refundRows(returned.id);

      expect(positiveResults, isNotEmpty);
      expect(await _refundTotal(returned.id), 40);
      expect(rows, hasLength(1));
      expect(await _refundJournalCount(returned.id), 1);
    },
  );

  test(
    'same-key concurrent purchase-return refunds reconcile once and retain accounting/outbox cardinality',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);
      final database = SqliteMigrationManager.database!;
      const refundKey = 'r17-purchase-return-same-key-race';
      final returnBefore = await database.customSelect(
        'SELECT id, document_type, payment_status, paid_amount, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(returned.id)],
      ).getSingle();
      final cashContext = await database.customSelect(
        '''
        SELECT s.id AS session_id FROM cash_locations l
        INNER JOIN cash_drawer_sessions s ON s.cash_location_id = l.id
        WHERE l.code = ? AND l.deleted_at = '' AND l.is_active = 1
          AND s.status = 'open' LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(_drawerCode),
        ],
      ).getSingle();

      final sameIntent = await Future.wait<double>(<Future<double>>[
        store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 40,
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        ),
        store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 40,
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        ),
      ]);
      final sequentialReplay = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 20),
      );
      final distinctIntent = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: 'r17-purchase-return-distinct-race',
        date: DateTime.utc(2026, 12, 20),
      );
      expect(sameIntent, <double>[40, 40]);
      expect(sequentialReplay, 40);
      expect(distinctIntent, 0);
      await expectLater(
        store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 39,
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        ),
        throwsStateError,
      );
      await expectLater(
        store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 40,
          notes: 'Changed refund notes',
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        ),
        throwsStateError,
      );
      expect(await _refundRows(returned.id), hasLength(1));
      expect(await _refundTotal(returned.id), 40);
      expect(await _refundJournalCount(returned.id), 1);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(
          cashContext.read<String>('session_id'),
        ),
        140,
      );
      final accountRows = await database.customSelect(
        "SELECT id FROM account_transactions WHERE reference_id = ? AND transaction_type = 'paymentReversal' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(returned.id)],
      ).get();
      expect(accountRows, hasLength(1));
      final returnAfter = await database.customSelect(
        'SELECT id, document_type, payment_status, paid_amount, version FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(returned.id)],
      ).getSingle();
      for (final column in <String>[
        'id',
        'document_type',
        'payment_status',
        'paid_amount',
        'version',
      ]) {
        expect(returnAfter.data[column], returnBefore.data[column]);
      }

      final eventCountBefore = await database.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'cash_accounting_delta'",
      ).getSingle();
      await store.sync.recordPhase8AccountingMutationForSync();
      final eventCountAfter = await database.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'cash_accounting_delta'",
      ).getSingle();
      expect(
        eventCountAfter.read<int>('count') - eventCountBefore.read<int>('count'),
        1,
      );
      final deltaRows = await database.customSelect('''
        SELECT e.id, e.is_synced,
               (SELECT COUNT(*) FROM pending_sync_changes p WHERE p.event_id = e.id) AS pending_count,
               (SELECT COUNT(*) FROM sync_queue q WHERE q.change_id = e.id) AS queue_count
        FROM sync_events e
        WHERE e.entity_type = 'cash_accounting_delta'
        ORDER BY e.sequence DESC LIMIT 1
        ''').get();
      expect(deltaRows, hasLength(1));
      if (deltaRows.single.read<int>('is_synced') == 1) {
        expect(deltaRows.single.read<int>('pending_count'), 0);
        expect(deltaRows.single.read<int>('queue_count'), 0);
      } else {
        expect(deltaRows.single.read<int>('pending_count'), 1);
        expect(deltaRows.single.read<int>('queue_count'), greaterThan(0));
      }
    },
  );

  test(
    'purchase-return refund re-reads the receipt after a stale entitlement read',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);
      const refundKey = 'r18-purchase-return-entitlement-barrier';
      final staleCallerReachedBarrier = Completer<void>();
      final releaseStaleCaller = Completer<void>();
      purchaseReturnRefundEntitlementBarrierForTesting = () async {
        if (!staleCallerReachedBarrier.isCompleted) {
          staleCallerReachedBarrier.complete();
          await releaseStaleCaller.future;
        }
      };

      try {
        final staleCaller = store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 40,
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        );
        await staleCallerReachedBarrier.future;

        // Let the winner commit after the stale caller's empty receipt read,
        // but before that caller calculates refundable entitlement.
        purchaseReturnRefundEntitlementBarrierForTesting = null;
        final winner = await store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 40,
          idempotencyKey: refundKey,
          date: DateTime.utc(2026, 12, 20),
        );
        releaseStaleCaller.complete();
        final staleResult = await staleCaller;

        expect(winner, 40);
        expect(staleResult, 40);
        expect(await _refundRows(returned.id), hasLength(1));
        expect(await _refundTotal(returned.id), 40);
        expect(await _refundJournalCount(returned.id), 1);
      } finally {
        purchaseReturnRefundEntitlementBarrierForTesting = null;
        if (!releaseStaleCaller.isCompleted) releaseStaleCaller.complete();
      }
    },
  );

  test(
    'purchase-return refund receipt retry repairs application cache after committed service write',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      final returned = await _createPurchaseReturn(store);
      final database = SqliteMigrationManager.database!;
      final cashContext = await database.customSelect(
        '''
        SELECT l.id AS location_id, s.id AS session_id
        FROM cash_locations l
        INNER JOIN cash_drawer_sessions s ON s.cash_location_id = l.id
        WHERE l.code = ? AND l.deleted_at = '' AND l.is_active = 1
          AND s.status = 'open' LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(_drawerCode),
        ],
      ).getSingle();
      await store.accounting.ensureLoaded();
      const refundKey = 'r17-refund-cache-repair-key';
      final serviceAmount = await PaymentVoucherService(database)
          .refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        purchaseReturnNo: returned.purchaseNo,
        supplierId: returned.supplierId,
        supplierName: returned.supplierName,
        cashLocationId: cashContext.read<String>('location_id'),
        cashDrawerSessionId: cashContext.read<String>('session_id'),
        requestedAmount: 40,
        currency: store.runtime.profile.baseCurrency,
        notes: 'Cash refund for purchase return ${returned.purchaseNo}',
        createdBy: store.security.activeUser?.fullName ?? '',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        refundKey: refundKey,
        date: DateTime.utc(2026, 12, 21),
      );
      expect(serviceAmount, 40);
      final accountRow = await database.customSelect(
        "SELECT id FROM account_transactions WHERE reference_id = ? AND transaction_type = 'paymentReversal' AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(returned.id)],
      ).getSingle();
      final movementId = accountRow.read<String>('id');
      expect(
        store.accounting.transactions.any((row) => row.id == movementId),
        isFalse,
      );

      final replay = await store.commerce.refundPurchaseReturnCash(
        purchaseReturnId: returned.id,
        amount: 40,
        idempotencyKey: refundKey,
        date: DateTime.utc(2026, 12, 21),
      );
      expect(replay, 40);
      expect(
        store.accounting.transactions.any((row) => row.id == movementId),
        isTrue,
      );
      expect(await _refundRows(returned.id), hasLength(1));
      expect(await _refundJournalCount(returned.id), 1);
    },
  );

  test(
    'concurrent ordinary supplier refunds cannot consume the same overpayment twice',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openRefundDrawer(store);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r06-ordinary-refund-product',
          code: 'AUD-R06-ORDINARY',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r06-ordinary-supplier',
        supplierName: 'Audit ordinary-refund supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'audit-r06-ordinary-refund-product',
            productName: 'Coffee',
            quantity: 10,
            unitCost: 4,
          ),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final cashContext = await database.customSelect(
        '''
        SELECT l.id AS location_id, s.id AS session_id
        FROM cash_locations l
        INNER JOIN cash_drawer_sessions s ON s.cash_location_id = l.id
        WHERE l.code = ? AND l.deleted_at = '' AND l.is_active = 1
          AND s.status = 'open'
        LIMIT 1
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(_drawerCode),
        ],
      ).getSingle();

      final payment = await PaymentVoucherService(database).createPayment(
        id: 'audit-r06-ordinary-payment',
        voucherNo: 'PV-AUD-R06-ORDINARY',
        supplierId: purchase.supplierId,
        supplierName: purchase.supplierName,
        amount: 60,
        paymentMethod: 'Cash',
        cashLocationId: cashContext.read<String>('location_id'),
        cashDrawerSessionId: cashContext.read<String>('session_id'),
        allocations: <PaymentAllocationDraft>[
          PaymentAllocationDraft(
            referenceId: purchase.id,
            referenceNumber: purchase.purchaseNo,
            amount: 40,
            referenceAmount: 40,
            referenceCurrency: 'USD',
            exchangeRate: 1,
          ),
        ],
        notes: 'R06 ordinary supplier-refund overpayment fixture',
        createdBy: 'Audit owner',
        createdByUserId: store.security.activeUser!.id,
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
        idempotencyKey: 'audit-r06-ordinary-payment',
        date: DateTime.now().toUtc(),
      );
      expect(payment.unallocatedAmount, 20);
      expect(
        await PaymentVoucherService(database).refundableCashForPurchase(
          purchase.id,
          maxRefundAmount: 20,
        ),
        20,
      );

      Future<Object> refund(String key) async {
        try {
          return await store.commerce.refundPurchaseCash(
            purchaseId: purchase.id,
            amount: 20,
            idempotencyKey: key,
            date: DateTime.now().toUtc(),
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object>(<Future<Object>>[
        refund('r06-ordinary-refund-a'),
        refund('r06-ordinary-refund-b'),
      ]);
      final positiveResults = results.whereType<double>().where((x) => x > 0);
      expect(positiveResults, hasLength(1));
      expect(positiveResults.single, 20);
      expect(await refund('r06-ordinary-refund-a'), 0);
      expect(await refund('r06-ordinary-refund-b'), 0);

      final refunds = await database.customSelect(
        '''
        SELECT id, amount
        FROM cash_ledger_transactions
        WHERE type = 'supplier_refund' AND direction = 'in'
          AND reference_type = 'purchase_refund'
          AND reference_id LIKE ? AND reversal_of_id = ''
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).get();
      expect(refunds, hasLength(1));
      expect((refunds.single.data['amount'] as num).toDouble(), 20);

      final journal = await database.customSelect(
        '''
        SELECT COUNT(DISTINCT je.id) AS count,
               COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'purchase_refund'
          AND je.reference_id LIKE ?
          AND je.status = 'posted' AND je.deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>('${purchase.id}:%'),
        ],
      ).getSingle();
      expect((journal.data['count'] as num).toInt(), 1);
      expect((journal.data['debit'] as num).toDouble(), 20);
      expect((journal.data['credit'] as num).toDouble(), 20);

      final allocationReversals = await database.customSelect(
        '''
        SELECT COUNT(*) AS count
        FROM payment_allocations
        WHERE voucher_type = 'payment' AND reference_type = 'purchase'
          AND reference_id = ? AND allocation_kind = 'reversal'
          AND status = 'active' AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      expect((allocationReversals.data['count'] as num).toInt(), 0);

      final persistedPurchase = await database.customSelect(
        'SELECT paid_amount, payment_status FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(purchase.id),
        ],
      ).getSingle();
      expect((persistedPurchase.data['paid_amount'] as num).toDouble(), 40);
      expect(persistedPurchase.data['payment_status'], 'paid');
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(
          cashContext.read<String>('session_id'),
        ),
        60,
      );
    },
  );

}
