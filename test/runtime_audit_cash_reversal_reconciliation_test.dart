import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

typedef _Drawer = ({String locationId, String sessionId, String accountId});

Future<_Drawer> _openDrawer(AppStore store) async {
  final identity = store.runtime.identity;
  const code = 'AUD-REVERSAL-DRAWER';
  await AccountingService.createCashLocation(
    name: 'Audit reversal drawer',
    type: 'cash_drawer',
    code: code,
    isDefault: true,
    storeId: identity.storeId,
    branchId: identity.branchId,
    deviceId: store.sync.deviceId,
    createdBy: 'Audit owner',
  );
  final db = SqliteMigrationManager.database!;
  final location = await db.customSelect(
    "SELECT id, account_id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: const <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  final id = location.read<String>('id');
  await AccountingService.recordOpeningCashLocationBalance(
    cashLocationId: id,
    amount: 100,
    storeId: identity.storeId,
    branchId: identity.branchId,
    createdBy: 'Audit owner',
  );
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: code,
    openingBalance: 100,
    cashLocationId: id,
    openedBy: 'Audit owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: identity.storeId,
    branchId: identity.branchId,
    deviceId: store.sync.deviceId,
  );
  final session = await db.customSelect(
    "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
    variables: <Variable<Object>>[Variable<String>(id)],
  ).getSingle();
  return (
    locationId: id,
    sessionId: session.read<String>('id'),
    accountId: location.read<String>('account_id'),
  );
}

Future<Map<String, Object?>> _snapshot(_Drawer drawer, String reference) async {
  final db = SqliteMigrationManager.database!;
  final byReference = <Variable<Object>>[Variable<String>(reference)];
  final cash = await db.customSelect(
    '''
    SELECT id, reference_type, reversal_of_id, direction, amount,
           currency, cash_location_id, cash_drawer_session_id
    FROM cash_ledger_transactions
    WHERE reference_id = ? AND deleted_at = ''
    ORDER BY reversal_of_id, id
    ''',
    variables: byReference,
  ).get();
  final journals = await db.customSelect(
    '''
    SELECT je.id, je.status, je.reference_type, je.reversed_entry_id,
           jl.account_id, jl.debit, jl.credit, jl.currency
    FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_id = ? AND je.deleted_at = ''
    ORDER BY je.reversed_entry_id, je.id, jl.line_no
    ''',
    variables: byReference,
  ).get();
  final location = await db.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(drawer.locationId)],
  ).getSingle();
  return {
    'location balance': location.read<double>('current_balance'),
    'drawer expected cash':
        await AccountingService.calculateCashDrawerExpectedCash(drawer.sessionId),
    'cash rows': cash.map((row) => row.data).toList(),
    'journal lines': journals.map((row) => row.data).toList(),
  };
}

Future<double> _supplierBalance({
  required String supplierId,
  required String payableAccount,
  required bool journal,
}) async {
  final db = SqliteMigrationManager.database!;
  final sql = journal
      ? '''
        SELECT COALESCE(SUM(jl.credit - jl.debit), 0) AS balance
        FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE jl.account_id = ? AND jl.party_id = ?
          AND je.status IN ('posted', 'reversed') AND je.deleted_at = ''
        '''
      : '''
        SELECT COALESCE(SUM(credit - debit), 0) AS balance
        FROM account_transactions
        WHERE account_type = 'supplier' AND account_id = ? AND deleted_at = ''
        ''';
  final row = await db.customSelect(
    sql,
    variables: <Variable<Object>>[
      if (journal) Variable<String>(payableAccount),
      Variable<String>(supplierId),
    ],
  ).getSingle();
  return row.read<double>('balance');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'generic supplier return refund reversal refuses or restores every balance',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final drawer = await _openDrawer(store);
      const productId = 'audit-r10-product';
      const supplierId = 'audit-r10-supplier';
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(id: productId, code: 'AUD-R10', stock: 0, cost: 20)
            .copyWith(taxProfileId: TaxProfile.exemptId),
      );
      final source = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'Audit paid supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const [
          PurchaseItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 3,
            unitCost: 20,
          ),
        ],
      );
      final paid = await store.commerce.settlePurchasePayment(
        purchaseId: source.id,
        amount: 60,
        paymentMethod: 'Cash',
        idempotencyKey: 'audit-r10-payment',
      );
      expect(paid.paidAmount, 60);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(drawer.sessionId),
        40,
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.purchaseReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final returned = await store.commerce.createPurchaseReturn(
        sourcePurchaseId: source.id,
        items: [
          PurchaseItem(
            sourceLineId: source.items.single.lineId,
            productId: productId,
            productName: 'Coffee',
            quantity: 1,
            unitCost: 20,
          ),
        ],
        reason: 'Return one unit',
      );
      const refundKey = 'audit-r10-refund';
      final refundId = '${returned.id}:$refundKey';
      expect(
        await store.commerce.refundPurchaseReturnCash(
          purchaseReturnId: returned.id,
          amount: 20,
          idempotencyKey: refundKey,
        ),
        20,
      );

      final payable = await AccountingService.resolveAccountRole('accounts_payable');
      Future<double> balance({required bool journal}) => _supplierBalance(
            supplierId: supplierId,
            payableAccount: payable,
            journal: journal,
          );
      Future<double> entitlement() =>
          store.commerce.refundablePurchaseReturnCashAmount(returned.id);
      Future<List<Map<String, Object?>>> allocations() async {
        final rows = await db.customSelect(
          '''
          SELECT id, voucher_id, amount, status, reversal_of_id
          FROM payment_allocations WHERE reference_id = ? AND deleted_at = ''
          ORDER BY id
          ''',
          variables: <Variable<Object>>[Variable<String>(source.id)],
        ).get();
        return rows.map((row) => row.data).toList();
      }

      final before = await _snapshot(drawer, refundId);
      final beforeLedger = before['cash rows']! as List<Map<String, Object?>>;
      final originalId = beforeLedger.single['id'];
      expect(beforeLedger.single['direction'], 'in');
      expect(beforeLedger.single['amount'], 20);
      expect(before['location balance'], 60);
      expect(before['drawer expected cash'], 60);
      expect(await entitlement(), 0);
      expect(await balance(journal: false), 0);
      expect(await balance(journal: true), 0);
      final allocated = await allocations();
      expect(allocated.single['amount'], 60);
      expect(allocated.single['status'], 'active');

      final reversal = CashReversalService(db);
      Future<int> reverse() => reversal.reverseReference(
            referenceType: 'purchase_return_refund',
            referenceId: refundId,
            reason: 'Audit correction to collected refund',
            deviceId: store.sync.deviceId,
          );
      int count;
      try {
        count = await reverse();
      } on StateError {
        // The cash-history UI does not expose this type. The generic service
        // may consistently reject it without mutating any subsystem.
        count = 0;
      }

      final after = await _snapshot(drawer, refundId);
      expect(await allocations(), allocated);
      expect(await store.inventory.totalStockFromSqlite(productId), 2);
      if (count == 0) {
        expect(after, before);
        expect(await entitlement(), 0);
        expect(await balance(journal: false), 0);
        expect(await balance(journal: true), 0);
      } else {
        expect(count, 1);
        final cash = after['cash rows']! as List<Map<String, Object?>>;
        final lines = after['journal lines']! as List<Map<String, Object?>>;
        expect(cash, hasLength(2));
        expect(cash.first, beforeLedger.single);
        expect(cash.last['id'], isNot(originalId));
        expect(
          cash.last,
          containsPair('reference_type', 'purchase_return_refund_reversal'),
        );
        expect(cash.last['reversal_of_id'], originalId);
        expect(
          (
            cash.last['direction'],
            cash.last['amount'],
            cash.last['currency'],
            cash.last['cash_location_id'],
            cash.last['cash_drawer_session_id'],
          ),
          ('out', 20.0, 'USD', drawer.locationId, drawer.sessionId),
        );
        final originalLines = lines.where((row) => row['status'] == 'reversed');
        final reversingLines = lines.where((row) => row['status'] == 'posted');
        expect(originalLines, hasLength(2));
        expect(reversingLines.map((row) => (
              row['account_id'],
              row['debit'],
              row['credit'],
              row['currency'],
              row['reversed_entry_id'],
            )), unorderedEquals([
          (drawer.accountId, 0.0, 20.0, 'USD', originalLines.first['id']),
          (payable, 20.0, 0.0, 'USD', originalLines.first['id']),
        ]));
        expect(
          {
            'cash location': after['location balance'],
            'drawer': after['drawer expected cash'],
            'restored refund entitlement': await entitlement(),
            'supplier compatibility balance': await balance(journal: false),
            'supplier GL balance': await balance(journal: true),
          },
          {
            'cash location': 40.0,
            'drawer': 40.0,
            'restored refund entitlement': 20.0,
            'supplier compatibility balance': -20.0,
            'supplier GL balance': -20.0,
          },
        );
        expect(await reverse(), 0);
        expect(await _snapshot(drawer, refundId), after);
        expect(await balance(journal: false), -20);
      }
    },
  );

  test('a closed accounting period blocks a cash deposit reversal atomically',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    final drawer = await _openDrawer(store);
    final identity = store.runtime.identity;
    final deposit = await CashOperationService(db, authorization: store).deposit(
      cashLocationId: drawer.locationId,
      cashDrawerSessionId: drawer.sessionId,
      counterpartAccountId: 'acc_owner_capital',
      amount: 25,
      storeId: identity.storeId,
      branchId: identity.branchId,
      deviceId: store.sync.deviceId,
      idempotencyKey: 'audit-closed-cash-deposit',
    );
    final now = DateTime.now().toUtc();
    await AccountingService.createAccountingPeriod(
      name: 'Audit closed drawer period',
      startDate: now.subtract(const Duration(days: 1)),
      endDate: now.add(const Duration(days: 1)),
      storeId: identity.storeId,
      branchId: identity.branchId,
    );
    final period = await db.customSelect(
      "SELECT id FROM accounting_periods WHERE name = 'Audit closed drawer period'",
    ).getSingle();
    await AccountingService.closeAccountingPeriod(
      periodId: period.read<String>('id'),
      closedBy: 'Audit owner',
    );

    Future<Map<String, Object?>> operationRow() async {
      final row = await db.customSelect(
        'SELECT status, reversed_at, reversal_reason FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();
      return row.data;
    }

    final before = await _snapshot(drawer, deposit.id);
    final operationBefore = await operationRow();
    expect(operationBefore['status'], 'posted');
    expect(before['location balance'], 125);
    expect(before['drawer expected cash'], 125);
    var rejected = false;
    try {
      await CashReversalService(db).reverseReference(
        referenceType: 'cash_deposit',
        referenceId: deposit.id,
        reason: 'Correction inside closed period',
        createdBy: 'Audit owner',
        deviceId: store.sync.deviceId,
      );
    } on StateError {
      rejected = true;
    }

    expect(
      {
        'rejected': rejected,
        'cash and journals': await _snapshot(drawer, deposit.id),
        'operation': await operationRow(),
      },
      {
        'rejected': true,
        'cash and journals': before,
        'operation': operationBefore,
      },
    );
  });
}
