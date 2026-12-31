import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_aging_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/accounting_account.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/manufacturing.dart';
import 'support/test_business_session_context.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<VentioDriftDatabase> _openDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<AccountingAccount> _createAccount({
  required String code,
  required String name,
  required String type,
  required String normalBalance,
}) {
  return AccountingService.createAccount(
    code: code,
    name: name,
    type: type,
    normalBalance: normalBalance,
  );
}

Future<String> _postEntry({
  required String referenceType,
  required String referenceId,
  required DateTime date,
  required List<JournalLineDraft> lines,
}) {
  return AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: date,
      referenceType: referenceType,
      referenceId: referenceId,
      referenceNo: referenceId,
      description: referenceType + ' ' + referenceId,
      lines: lines,
    ),
  );
}

Future<String> _createCashLocation(
  VentioDriftDatabase db, {
  required String name,
  required String type,
  required String code,
}) async {
  await AccountingService.createCashLocation(
    name: name,
    type: type,
    code: code,
  );
  final row = await db.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(code.toUpperCase())],
  ).getSingle();
  return row.data['id'].toString();
}

void main() {
  test(
    'customer aging applies later receipts to the oldest open invoice and reports the correct bucket',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);

      final receivable = await _createAccount(
        code: '9981',
        name: 'Aging customer receivable',
        type: 'asset',
        normalBalance: 'debit',
      );
      final revenue = await _createAccount(
        code: '9982',
        name: 'Aging sales revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_customers_account_id',
        accountId: receivable.id,
      );

      await _postEntry(
        referenceType: 'aging_sale',
        referenceId: 'customer-invoice-100',
        date: DateTime.utc(2026, 3, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: receivable.id,
            debit: 100,
            credit: 0,
            partyType: 'customer',
            partyId: 'customer-1',
            partyName: 'Customer One',
          ),
          JournalLineDraft(
            accountId: revenue.id,
            debit: 0,
            credit: 100,
          ),
        ],
      );
      await _postEntry(
        referenceType: 'aging_receipt',
        referenceId: 'customer-receipt-40',
        date: DateTime.utc(2026, 3, 20),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: receivable.id,
            debit: 0,
            credit: 40,
            partyType: 'customer',
            partyId: 'customer-1',
            partyName: 'Customer One',
          ),
          JournalLineDraft(
            accountId: 'acc_cash',
            debit: 40,
            credit: 0,
          ),
        ],
      );

      final report = await AccountingAgingService.customerAgingReport(
        asOfDate: DateTime.utc(2026, 4, 10),
      );
      expect(report.total, 60);
      expect(report.rows, hasLength(1));
      expect(report.rows.single.partyId, 'customer-1');
      expect(report.rows.single.partyName, 'Customer One');
      expect(report.rows.single.days31To60, 60);
      expect(report.rows.single.current, 0);
      expect(report.openDocuments, hasLength(1));
      expect(report.openDocuments.single.openAmount, 60);
      expect(report.openDocuments.single.number, 'customer-invoice-100');
    },
  );

  test(
    'supplier aging applies later payments to the oldest purchase and reports the correct bucket',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);

      final payable = await _createAccount(
        code: '9983',
        name: 'Aging supplier payable',
        type: 'liability',
        normalBalance: 'credit',
      );
      final inventory = await _createAccount(
        code: '9984',
        name: 'Aging purchase offset',
        type: 'asset',
        normalBalance: 'debit',
      );
      await AccountingService.updateDefaultAccount(
        key: 'default_suppliers_account_id',
        accountId: payable.id,
      );

      await _postEntry(
        referenceType: 'aging_purchase',
        referenceId: 'supplier-invoice-150',
        date: DateTime.utc(2026, 2, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: inventory.id,
            debit: 150,
            credit: 0,
          ),
          JournalLineDraft(
            accountId: payable.id,
            debit: 0,
            credit: 150,
            partyType: 'supplier',
            partyId: 'supplier-1',
            partyName: 'Supplier One',
          ),
        ],
      );
      await _postEntry(
        referenceType: 'aging_payment',
        referenceId: 'supplier-payment-50',
        date: DateTime.utc(2026, 3, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: payable.id,
            debit: 50,
            credit: 0,
            partyType: 'supplier',
            partyId: 'supplier-1',
            partyName: 'Supplier One',
          ),
          JournalLineDraft(
            accountId: 'acc_cash',
            debit: 0,
            credit: 50,
          ),
        ],
      );

      final report = await AccountingAgingService.supplierAgingReport(
        asOfDate: DateTime.utc(2026, 4, 10),
      );
      expect(report.total, 100);
      expect(report.rows, hasLength(1));
      expect(report.rows.single.partyId, 'supplier-1');
      expect(report.rows.single.partyName, 'Supplier One');
      expect(report.rows.single.days61To90, 100);
      expect(report.rows.single.current, 0);
      expect(report.openDocuments, hasLength(1));
      expect(report.openDocuments.single.openAmount, 100);
    },
  );

  test(
    'cash and bank movement report derives inflow, outflow, and net from posted journal lines',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);

      final cashId = await AccountingService.resolveAccountRole('cash');
      final revenue = await _createAccount(
        code: '9985',
        name: 'Cash movement revenue',
        type: 'revenue',
        normalBalance: 'credit',
      );
      final expense = await _createAccount(
        code: '9986',
        name: 'Cash movement expense',
        type: 'expense',
        normalBalance: 'debit',
      );

      await _postEntry(
        referenceType: 'cash_movement_test',
        referenceId: 'cash-in-30',
        date: DateTime.utc(2026, 4, 1),
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: cashId, debit: 30, credit: 0),
          JournalLineDraft(accountId: revenue.id, debit: 0, credit: 30),
        ],
      );
      await _postEntry(
        referenceType: 'cash_movement_test',
        referenceId: 'cash-out-8',
        date: DateTime.utc(2026, 4, 2),
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: expense.id, debit: 8, credit: 0),
          JournalLineDraft(accountId: cashId, debit: 0, credit: 8),
        ],
      );

      final rows = await AccountingService.cashBankMovementReport();
      final cash = rows.singleWhere((row) => row.accountId == cashId);
      expect(cash.moneyIn, 30);
      expect(cash.moneyOut, 8);
      expect(cash.closingBalance, 22);
    },
  );

  test(
    'cash balance monitoring report reads the linked location balance and account',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);

      final locationId = await _createCashLocation(
        db,
        name: 'Report Vault',
        type: 'main_vault',
        code: 'report-vault',
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId,
        amount: 75,
      );

      final rows = await AccountingService.listCashBalancesReport();
      final location = rows.singleWhere((row) => row.id == locationId);
      expect(location.name, 'Report Vault');
      expect(location.type, 'main_vault');
      expect(location.balance, 75);
      expect(location.accountCode, isNotEmpty);
      expect(location.accountName, isNotEmpty);
    },
  );

  test(
    'cash drawer variance report classifies the closed shift and preserves counted amounts',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);
      final authorization = TestBusinessSessionContext();
      final locationId = await _createCashLocation(
        db,
        name: 'Variance Drawer',
        type: 'cash_drawer',
        code: 'variance-drawer',
      );

      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'Variance Shift',
        openingBalance: 100,
        cashLocationId: locationId,
        openedBy: 'tester',
        storeId: 'store-1',
        branchId: 'main',
        deviceId: authorization.deviceId,
      );
      final session = await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      final sessionId = session.data['id'].toString();

      await AccountingService.closeCashDrawer(
        authorization: authorization,
        sessionId: sessionId,
        countedCash: 96,
        closedBy: 'tester',
      );

      final rows = await AccountingService.listCashDrawerVarianceReport();
      final variance = rows.singleWhere((row) => row.id == sessionId);
      expect(variance.type, 'shortage');
      expect(variance.status, 'closed');
      expect(variance.debit, 100);
      expect(variance.credit, 96);
      expect(variance.balance, -4);
    },
  );

  test(
    'cash transfer audit report links the transfer amount to both named locations and its journal',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);
      final authorization = TestBusinessSessionContext();
      final fromId = await _createCashLocation(
        db,
        name: 'Transfer Source',
        type: 'main_vault',
        code: 'transfer-source',
      );
      final toId = await _createCashLocation(
        db,
        name: 'Transfer Destination',
        type: 'bank',
        code: 'transfer-destination',
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: fromId,
        amount: 100,
      );

      final transferId = await AccountingService.createCashTransfer(
        authorization: authorization,
        fromLocationId: fromId,
        toLocationId: toId,
        amount: 25,
        createdBy: 'tester',
        storeId: 'store-1',
        branchId: 'main',
        idempotencyKey: 'report-transfer-1',
      );

      final rows = await AccountingService.listCashTransferAuditReport();
      final transfer = rows.singleWhere((row) => row.id == transferId);
      expect(transfer.type, 'posted');
      expect(transfer.balance, 25);
      expect(transfer.accountCode, 'Transfer Source');
      expect(transfer.accountName, 'Transfer Destination');
      expect(transfer.referenceId, isNotEmpty);
    },
  );

  test(
    'RPT-012.calculation cash transfer audit report exposes the rounded fixture amount',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);
      final fromId = await _createCashLocation(
        db,
        name: 'RPT-012 rounded source',
        type: 'main_vault',
        code: 'rpt012-rounded-source',
      );
      final toId = await _createCashLocation(
        db,
        name: 'RPT-012 rounded destination',
        type: 'bank',
        code: 'rpt012-rounded-destination',
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: fromId,
        amount: 50,
      );
      final transferId = await AccountingService.createCashTransfer(
        authorization: TestBusinessSessionContext(),
        fromLocationId: fromId,
        toLocationId: toId,
        amount: 12.345,
        transferDate: DateTime.utc(2026, 12, 1),
        createdBy: 'RPT-012 calculation witness',
        idempotencyKey: 'rpt012-rounded-transfer',
      );

      final report = await AccountingService.listCashTransferAuditReport();
      final transfer = report.singleWhere((row) => row.id == transferId);
      final persisted = await db.customSelect(
        'SELECT amount, from_location_id, to_location_id '
        'FROM cash_transfers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).getSingle();

      expect(persisted.read<double>('amount'), 12.35);
      expect(persisted.read<String>('from_location_id'), fromId);
      expect(persisted.read<String>('to_location_id'), toId);
      expect(transfer.balance, 12.35);
      expect(transfer.accountCode, 'RPT-012 rounded source');
      expect(transfer.accountName, 'RPT-012 rounded destination');
      expect(transfer.type, 'posted');
    },
  );

  test(
    'manufacturing cost and waste reports expose the completed order and its waste line',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'report-raw',
        code: 'REPORT-RAW',
        name: 'Report Raw',
        stock: 0,
        cost: 2,
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'report-finished',
        code: 'REPORT-FG',
        name: 'Report Finished',
        stock: 0,
        cost: 0,
      ));
      final rawWarehouse = await store.inventory.createWarehouse(
        name: 'Report Raw Warehouse',
        code: 'RRAW',
      );
      final finishedWarehouse = await store.inventory.createWarehouse(
        name: 'Report Finished Warehouse',
        code: 'RFG',
      );
      await store.inventory.adjustStock(
        productId: 'report-raw',
        warehouseId: rawWarehouse.id,
        quantityDelta: 10,
        reason: 'Report test opening stock',
      );
      final bom = await store.inventory.createBillOfMaterials(
        name: 'Report Manufacturing BOM',
        outputProductId: 'report-finished',
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: 'report-raw',
            productName: 'Report Raw',
            quantity: 4,
            unitCost: 999,
          ),
        ],
      );
      final started = await store.inventory.startManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: rawWarehouse.id,
        finishedGoodsWarehouseId: finishedWarehouse.id,
      );
      await store.inventory.finishManufacturingOrder(
        orderId: started.id,
        actualQuantity: 1,
        actualConsumedQuantities: const <String, double>{'report-raw': 4},
        wasteQuantities: const <String, double>{'report-raw': 1},
        wasteReasons: const <String, String>{'report-raw': 'Trim loss'},
      );

      final costRows = await AccountingService.manufacturingOrderCostReport();
      final cost = costRows.singleWhere((row) => row.orderId == started.id);
      expect(cost.totalMaterialCost, closeTo(8, 0.0001));
      expect(cost.wasteValue, closeTo(2, 0.0001));
      expect(cost.eligibleCost, closeTo(6, 0.0001));
      expect(cost.actualUnitCost, closeTo(6, 0.0001));
      expect(cost.journalEntryId, isNotEmpty);

      final wasteRows = await AccountingService.manufacturingWasteReport();
      final waste = wasteRows.singleWhere((row) => row.orderId == started.id);
      expect(waste.productId, 'report-raw');
      expect(waste.quantity, 1);
      expect(waste.unitCost, closeTo(2, 0.0001));
      expect(waste.value, closeTo(2, 0.0001));
      expect(waste.reason, 'Trim loss');
    },
  );

  test(
    'chart of accounts read includes inactive accounts and preserves hierarchy',
    () async {
      final db = await _openDb();
      addTearDown(SqliteMigrationManager.resetForTesting);

      final parent = await AccountingService.createAccount(
        code: '9987',
        name: 'Chart test group',
        type: 'expense',
        normalBalance: 'debit',
        isPostable: false,
      );
      final child = await AccountingService.createAccount(
        code: '9988',
        name: 'Chart test child',
        type: 'expense',
        normalBalance: 'debit',
        parentId: parent.id,
      );
      await AccountingService.setAccountActive(
        accountId: child.id,
        active: false,
      );

      final active = await AccountingService.listAccounts();
      expect(active.any((row) => row.id == child.id), isFalse);
      final all = await AccountingService.listAccounts(activeOnly: false);
      final savedParent = all.singleWhere((row) => row.id == parent.id);
      final savedChild = all.singleWhere((row) => row.id == child.id);
      expect(savedParent.isPostable, isFalse);
      expect(savedChild.parentId, parent.id);
      expect(savedChild.isActive, isFalse);
    },
  );
}
