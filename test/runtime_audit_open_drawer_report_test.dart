import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _openReportDatabase() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<String> _createDrawerLocation(
  VentioDriftDatabase db, {
  required String name,
  required String code,
}) async {
  await AccountingService.createCashLocation(
    name: name,
    type: 'cash_drawer',
    code: code,
  );
  final row = await db.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(code.toUpperCase())],
  ).getSingle();
  return row.data['id'].toString();
}

Future<String> _sessionId(
  VentioDriftDatabase db,
  String cashLocationId,
) async {
  final row = await db.customSelect(
    'SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ?',
    variables: <Variable<Object>>[Variable<String>(cashLocationId)],
  ).getSingle();
  return row.data['id'].toString();
}

void main() {
  test(
    'open drawer report separates session movements and excludes deleted or closed rows',
    () async {
      final db = await _openReportDatabase();
      addTearDown(SqliteMigrationManager.resetForTesting);
      final authorization = TestBusinessSessionContext();

      final firstLocation = await _createDrawerLocation(
        db,
        name: 'Audit Drawer One',
        code: 'audit-drawer-one',
      );
      final secondLocation = await _createDrawerLocation(
        db,
        name: 'Audit Drawer Two',
        code: 'audit-drawer-two',
      );
      final closedLocation = await _createDrawerLocation(
        db,
        name: 'Audit Closed Drawer',
        code: 'audit-drawer-closed',
      );

      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'AUD-OPEN-1',
        openingBalance: 100,
        cashLocationId: firstLocation,
        openedBy: 'report-auditor',
        storeId: 'store-1',
        branchId: 'main',
        deviceId: authorization.deviceId,
      );
      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'AUD-OPEN-2',
        openingBalance: 40,
        cashLocationId: secondLocation,
        openedBy: 'report-auditor',
        storeId: 'store-1',
        branchId: 'main',
        deviceId: authorization.deviceId,
      );
      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'AUD-CLOSED',
        openingBalance: 10,
        cashLocationId: closedLocation,
        openedBy: 'report-auditor',
        storeId: 'store-1',
        branchId: 'main',
        deviceId: authorization.deviceId,
      );

      final firstSession = await _sessionId(db, firstLocation);
      final secondSession = await _sessionId(db, secondLocation);
      final closedSession = await _sessionId(db, closedLocation);
      final ledger = CashLedgerService(db);
      final occurredAt = DateTime.utc(2026, 8, 20, 12);

      await ledger.append(
        id: 'audit-drawer-in',
        type: 'audit_receipt',
        direction: 'in',
        amount: 25,
        cashLocationId: firstLocation,
        cashDrawerSessionId: firstSession,
        occurredAt: occurredAt,
        storeId: 'store-1',
        branchId: 'main',
      );
      await ledger.append(
        id: 'audit-drawer-out',
        type: 'audit_expense',
        direction: 'out',
        amount: 10,
        cashLocationId: firstLocation,
        cashDrawerSessionId: firstSession,
        occurredAt: occurredAt,
        storeId: 'store-1',
        branchId: 'main',
      );
      await ledger.append(
        id: 'audit-drawer-deleted',
        type: 'audit_deleted',
        direction: 'in',
        amount: 500,
        cashLocationId: firstLocation,
        cashDrawerSessionId: firstSession,
        occurredAt: occurredAt,
        storeId: 'store-1',
        branchId: 'main',
      );
      await db.customStatement(
        "UPDATE cash_ledger_transactions SET deleted_at = '2026-08-21T00:00:00.000Z' WHERE id = 'audit-drawer-deleted'",
      );
      await ledger.append(
        id: 'audit-second-drawer-out',
        type: 'audit_expense',
        direction: 'out',
        amount: 3.25,
        cashLocationId: secondLocation,
        cashDrawerSessionId: secondSession,
        occurredAt: occurredAt,
        storeId: 'store-1',
        branchId: 'main',
      );

      // Independent session arithmetic is 100 + 25 - 10 = 115 and
      // 40 - 3.25 = 36.75. The deleted 500 inflow must not be counted.
      await db.customStatement(
        "UPDATE cash_locations SET current_balance = 115 WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(firstLocation)],
      );
      await db.customStatement(
        "UPDATE cash_locations SET current_balance = 36.75 WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(secondLocation)],
      );
      await db.customStatement(
        "UPDATE cash_drawer_sessions SET expected_cash = 115 WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(firstSession)],
      );
      await db.customStatement(
        "UPDATE cash_drawer_sessions SET expected_cash = 36.75 WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(secondSession)],
      );
      await db.customStatement(
        "UPDATE cash_drawer_sessions SET status = 'closed' WHERE id = ?",
        variables: <Variable<Object>>[Variable<String>(closedSession)],
      );

      final rows = await AccountingService.listOpenCashDrawersReport();
      expect(rows, hasLength(2));

      final first = rows.singleWhere((row) => row.id == firstSession);
      expect(first.name, 'AUD-OPEN-1');
      expect(first.type, 'open');
      expect(first.status, 'open');
      expect(first.accountName, 'Audit Drawer One');
      expect(first.referenceId, firstLocation);
      expect(first.debit, 100);
      expect(first.credit, 115);
      expect(first.balance, 115);

      final second = rows.singleWhere((row) => row.id == secondSession);
      expect(second.name, 'AUD-OPEN-2');
      expect(second.status, 'open');
      expect(second.accountName, 'Audit Drawer Two');
      expect(second.referenceId, secondLocation);
      expect(second.debit, 40);
      expect(second.credit, 36.75);
      expect(second.balance, 36.75);
      expect(rows.any((row) => row.id == closedSession), isFalse);
    },
  );
}
