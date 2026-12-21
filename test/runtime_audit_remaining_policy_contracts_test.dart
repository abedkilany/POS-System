import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'inventory classification repairs an offsetting negative category without changing total value (R16)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      for (final product in <Product>[
        support.phase5Product(
          id: 'audit-r16-raw',
          code: 'AUD-R16-RAW',
          stock: 0,
          cost: 3,
        ),
        support.phase5Product(
          id: 'audit-r16-finished',
          code: 'AUD-R16-FG',
          stock: 0,
          cost: 0,
        ),
        support.phase5Product(
          id: 'audit-r16-merchandise',
          code: 'AUD-R16-MERCH',
          stock: 0,
          cost: 5,
        ),
      ]) {
        await store.catalog.addOrUpdateProduct(product);
      }
      final warehouse = await store.inventory.createWarehouse(
        name: 'Audit R16 warehouse',
        code: 'AUD-R16-W',
      );
      await store.inventory.adjustStock(
        productId: 'audit-r16-raw',
        warehouseId: warehouse.id,
        quantityDelta: 3,
        reason: 'seed raw value',
      );
      await store.inventory.adjustStock(
        productId: 'audit-r16-merchandise',
        warehouseId: warehouse.id,
        quantityDelta: 4,
        reason: 'seed merchandise value',
      );
      await store.inventory.createBillOfMaterials(
        name: 'Audit R16 classification BOM',
        outputProductId: 'audit-r16-finished',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'audit-r16-raw',
            productName: 'Audit R16 raw material',
            quantity: 2,
            unitCost: 3,
          ),
        ],
      );
      final db = SqliteMigrationManager.database!;
      expect(
        await AccountingService.reconcileInventoryAccountClassification(
          database: db,
          referenceContext: 'audit-r16-seed',
        ),
        isTrue,
      );
      final rawAccount = await AccountingService.resolveAccountRole('inventory_raw');
      final merchandiseAccount =
          await AccountingService.resolveAccountRole('inventory_merchandise');
      final finishedAccount =
          await AccountingService.resolveAccountRole('inventory_finished');
      final beforeRaw = await db.customSelect(
        "SELECT COALESCE(SUM(jl.debit - jl.credit), 0) AS balance FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id WHERE jl.account_id = ? AND je.deleted_at = '' AND je.status IN ('posted', 'reversed')",
        variables: <Variable<Object>>[Variable<String>(rawAccount)],
      ).getSingle();
      final transfer = (beforeRaw.read<double>('balance') as num).toDouble() + 1;
      final beforeTotal = await db.customSelect(
        "SELECT COALESCE(SUM(jl.debit - jl.credit), 0) AS balance FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id WHERE jl.account_id IN (?, ?) AND je.deleted_at = '' AND je.status IN ('posted', 'reversed')",
        variables: <Variable<Object>>[
          Variable<String>(rawAccount),
          Variable<String>(merchandiseAccount),
        ],
      ).getSingle();

      await AccountingService.createManualJournalEntry(
        entryDate: DateTime(2026, 8, 20),
        description: 'Audit R16 offset inventory classification',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: merchandiseAccount,
            debit: transfer,
            credit: 0,
          ),
          JournalLineDraft(
            accountId: rawAccount,
            debit: 0,
            credit: transfer,
          ),
        ],
      );
      expect(
        await AccountingService.reconcileInventoryAccountClassification(
          database: db,
          referenceContext: 'audit-r16-offset-repair',
        ),
        isTrue,
      );

      Future<double> accountBalance(String accountId) async {
        final row = await db.customSelect(
          "SELECT COALESCE(SUM(jl.debit - jl.credit), 0) AS balance FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id WHERE jl.account_id = ? AND je.deleted_at = '' AND je.status IN ('posted', 'reversed')",
          variables: <Variable<Object>>[Variable<String>(accountId)],
        ).getSingle();
        return row.read<double>('balance');
      }

      final afterTotal = await db.customSelect(
        "SELECT COALESCE(SUM(jl.debit - jl.credit), 0) AS balance FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id WHERE jl.account_id IN (?, ?) AND je.deleted_at = '' AND je.status IN ('posted', 'reversed')",
        variables: <Variable<Object>>[
          Variable<String>(rawAccount),
          Variable<String>(merchandiseAccount),
        ],
      ).getSingle();
      expect(afterTotal.read<double>('balance'), beforeTotal.read<double>('balance'));
      expect(await accountBalance(rawAccount), 9);
      expect(await accountBalance(merchandiseAccount), 20);
      expect(await accountBalance(finishedAccount), 0);
    },
  );

  test(
    'reopening a drawer at a higher count requires an explicit funding movement (R18)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final identity = store.runtime.identity;
      await AccountingService.createCashLocation(
        name: 'Audit reopening drawer',
        type: 'cash_drawer',
        code: 'AUD-R18-DRAWER',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      final db = SqliteMigrationManager.database!;
      final location = await db.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'AUD-R18-DRAWER' AND deleted_at = ''",
      ).getSingle();
      final locationId = location.read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId,
        amount: 100,
        storeId: identity.storeId,
        branchId: identity.branchId,
        createdBy: 'Audit owner',
      );
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'AUD-R18-DRAWER',
        openingBalance: 100,
        cashLocationId: locationId,
        openedBy: 'Audit owner',
        openedByUserId: store.security.activeUser!.id,
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      final openSession = await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      await AccountingService.closeCashDrawer(
        authorization: store,
        sessionId: openSession.read<String>('id'),
        countedCash: 100,
        closedBy: 'Audit owner',
      );

      await expectLater(
        AccountingService.openCashDrawer(
          authorization: store,
          drawerNo: 'AUD-R18-DRAWER',
          openingBalance: 150,
          cashLocationId: locationId,
          openedBy: 'Audit owner',
          openedByUserId: store.security.activeUser!.id,
          storeId: identity.storeId,
          branchId: identity.branchId,
          deviceId: identity.deviceId,
        ),
        throwsStateError,
      );
      final persisted = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      expect(persisted.read<double>('current_balance'), 100);
    },
  );

  test(
    'cheque clear and bounce remain informational and cannot repost a terminal cheque (R20)',
    () async {
      await support.readyPhase5SqliteStore();
      await AccountingService.createCheque(
        chequeNo: 'AUD-R20-CLEAR',
        direction: 'received',
        partyType: 'customer',
        partyId: 'audit-customer',
        partyName: 'Audit customer',
        bankName: 'Audit bank',
        dueDate: DateTime.utc(2026, 9, 1),
        amount: 40,
        storeId: 'ST-PHASE5',
        branchId: 'BR-PHASE5',
      );
      final db = SqliteMigrationManager.database!;
      final cheque = await db.customSelect(
        "SELECT id FROM cheques WHERE cheque_no = 'AUD-R20-CLEAR'",
      ).getSingle();
      final chequeId = cheque.read<String>('id');
      await AccountingService.settleCheque(chequeId: chequeId);
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'late duplicate attempt',
      );
      final state = await db.customSelect(
        'SELECT status FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      final journalRows = await db.customSelect(
        "SELECT id FROM journal_entries WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();
      final cashRows = await db.customSelect(
        "SELECT id FROM cash_ledger_transactions WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();
      expect(state.read<String>('status'), 'cleared');
      expect(journalRows, isEmpty);
      expect(cashRows, isEmpty);
    },
  );

  test(
    'manual journal cannot change an operational cash account without a cash event (R24)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final cash = await AccountingService.resolveAccountRole('cash');
      final capital = await AccountingService.resolveAccountRole('owner_capital');
      final before = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'manual_journal' AND deleted_at = ''",
      ).getSingle();

      await expectLater(
        AccountingService.createManualJournalEntry(
          entryDate: DateTime(2026, 8, 20),
          description: 'Audit attempt to change drawer GL directly',
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cash, debit: 25, credit: 0),
            JournalLineDraft(accountId: capital, debit: 0, credit: 25),
          ],
        ),
        throwsStateError,
      );
      final after = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'manual_journal' AND deleted_at = ''",
      ).getSingle();
      expect(after.read<int>('n'), before.read<int>('n'));
    },
  );

  test(
    'role manager cannot grant accounting authority outside the actor permission set (R29)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-r29-role-actor',
          fullName: 'Limited role manager',
          username: 'audit-r29-role-actor',
          passwordHash: '',
          roleId: 'audit-r29-empty-role',
          extraPermissions: <String>{AppPermission.rolesManage},
        ),
        currentRole: 'Limited role manager',
        permissions: const <String>{AppPermission.rolesManage},
        rememberLogin: false,
      );

      await expectLater(
        store.security.addOrUpdateRole(
          const UserRole(
            id: 'audit-r29-accounting-delegate',
            name: 'Unauthorized accounting delegate',
            permissions: <String>{AppPermission.accountingManage},
          ),
        ),
        throwsStateError,
      );
      expect(
        store.security.roles.any(
          (role) => role.id == 'audit-r29-accounting-delegate',
        ),
        isFalse,
      );
    },
  );

  test(
    'cash settlement requires both party payment permission and cash-box permission (R33)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;

      Future<int> receiptCount() async {
        final row = await db.customSelect(
          "SELECT COUNT(*) AS n FROM receipt_vouchers WHERE customer_id = 'audit-r33-customer'",
        ).getSingle();
        return row.read<int>('n');
      }

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-r33-payment-only',
          fullName: 'Payment only',
          username: 'audit-r33-payment-only',
          passwordHash: '',
          roleId: 'audit-r33-empty-role',
          extraPermissions: <String>{AppPermission.customersPaymentManage},
        ),
        currentRole: 'Payment only',
        permissions: const <String>{AppPermission.customersPaymentManage},
        rememberLogin: false,
      );
      await expectLater(
        store.commerce.settleAccountPayment(
          accountType: 'customer',
          accountId: 'audit-r33-customer',
          accountName: 'Audit customer',
          amount: 10,
          paymentMethod: 'Cash',
          idempotencyKey: 'audit-r33-payment-only',
        ),
        throwsStateError,
      );
      expect(await receiptCount(), 0);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'audit-r33-cash-only',
          fullName: 'Cash only',
          username: 'audit-r33-cash-only',
          passwordHash: '',
          roleId: 'audit-r33-empty-role',
          extraPermissions: <String>{AppPermission.cashBoxManage},
        ),
        currentRole: 'Cash only',
        permissions: const <String>{AppPermission.cashBoxManage},
        rememberLogin: false,
      );
      await expectLater(
        store.commerce.settleAccountPayment(
          accountType: 'customer',
          accountId: 'audit-r33-customer',
          accountName: 'Audit customer',
          amount: 10,
          paymentMethod: 'Cash',
          idempotencyKey: 'audit-r33-cash-only',
        ),
        throwsStateError,
      );
      expect(await receiptCount(), 0);
    },
  );

  test(
    'sensitive authorization is consumed by its first matching operation (R30)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const action = SensitiveAction.rolesManage;
      expect(
        await store.security.authorizeSensitiveAction(
          action: action,
          password: 'OwnerPass123',
          validity: const Duration(minutes: 1),
        ),
        isTrue,
      );

      // Switch off the fixture's domain-test bypass while retaining the
      // in-memory AppStore session and its just-issued authorization.
      await LocalDatabaseService.resetForTesting();
      store.security.requireSensitiveActionAuthorization(action);
      expect(
        () => store.security.requireSensitiveActionAuthorization(action),
        throwsA(isA<SensitiveActionAuthRequiredException>()),
      );
    },
  );

  test(
    'cash reversal service rejects an accounting-only session (R32)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      const locationCode = 'AUD-R32-CASH';
      await AccountingService.createCashLocation(
        name: 'Audit R32 cash location',
        type: 'cash_drawer',
        code: locationCode,
        isDefault: true,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.sync.deviceId,
        createdBy: 'Audit owner',
      );
      final location = await db.customSelect(
        "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[Variable<String>(locationCode)],
      ).getSingle();
      final incomeAccount =
          await AccountingService.resolveAccountRole('other_income');
      final deposit = await CashOperationService(
        db,
        authorization: store,
      ).deposit(
        cashLocationId: location.read<String>('id'),
        amount: 10,
        counterpartAccountId: incomeAccount,
        createdBy: 'Audit owner',
        createdByUserId: store.security.activeUser!.id,
        deviceId: store.sync.deviceId,
        branchId: store.runtime.identity.branchId,
        storeId: store.runtime.identity.storeId,
      );
      final owner = store.security.activeUser!;
      await store.security.applySessionUser(
        activeUser: owner,
        currentRole: 'Accounting only',
        permissions: <String>{AppPermission.accountingManage},
        rememberLogin: true,
      );
      final before = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cash_ledger_transactions WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();

      await expectLater(
        CashReversalService(db).reverseReference(
          referenceType: 'cash_deposit',
          referenceId: deposit.id,
          reason: 'Audit R32 restricted reversal',
        ),
        throwsStateError,
      );
      final after = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cash_ledger_transactions WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();
      expect(after.read<int>('count'), before.read<int>('count'));
    },
  );
}
