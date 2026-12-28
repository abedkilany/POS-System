import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _openDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

Future<String> _createLocation(
  VentioDriftDatabase database, {
  required String name,
  required String type,
  required String code,
}) async {
  await AccountingService.createCashLocation(
    name: name,
    type: type,
    code: code,
  );
  final row = await database.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: <Variable<Object>>[Variable<String>(code)],
  ).getSingle();
  return row.data['id'].toString();
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'AUD-T01C-R12-A1-W2-CSH001-REVERSAL closing funded shift restores source cash and preserves session history',
    () async {
      final database = await _openDatabase();
      addTearDown(database.close);
      final authorization = TestBusinessSessionContext();
      final fundingLocation = await _createLocation(
        database,
        name: 'R12 W2 funding vault',
        type: 'main_vault',
        code: 'R12-A1-W2-FUNDING',
      );
      final drawerLocation = await _createLocation(
        database,
        name: 'R12 W2 cash drawer',
        type: 'cash_drawer',
        code: 'R12-A1-W2-DRAWER',
      );
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: fundingLocation,
        amount: 100,
      );

      await AccountingService.openCashDrawer(
        authorization: authorization,
        drawerNo: 'R12-A1-W2-DRAWER',
        openingBalance: 100,
        cashLocationId: drawerLocation,
        fundingLocationId: fundingLocation,
      );
      final opened = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(drawerLocation)],
      ).getSingle();
      final sessionId = opened.data['id'].toString();

      await AccountingService.closeCashDrawer(
        authorization: authorization,
        sessionId: sessionId,
        countedCash: 100,
        depositToLocationId: fundingLocation,
      );

      final balances = await database.customSelect(
        '''SELECT id, current_balance FROM cash_locations
           WHERE id IN (?, ?) ORDER BY id''',
        variables: <Variable<Object>>[
          Variable<String>(fundingLocation),
          Variable<String>(drawerLocation),
        ],
      ).get();
      expect(balances, hasLength(2));
      expect(
        balances.singleWhere((row) => row.data['id'] == fundingLocation)
            .data['current_balance'],
        100,
      );
      expect(
        balances.singleWhere((row) => row.data['id'] == drawerLocation)
            .data['current_balance'],
        0,
      );

      final session = await database.customSelect(
        'SELECT status, opening_balance, counted_cash FROM cash_drawer_sessions WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      expect(session.data['status'], 'closed');
      expect(session.data['opening_balance'], 100);
      expect(session.data['counted_cash'], 100);

      final transfers = await database.customSelect(
        '''SELECT from_location_id, to_location_id, amount, from_session_id,
                  idempotency_key
           FROM cash_transfers
           WHERE idempotency_key IN (?, ?) AND deleted_at = ''
           ORDER BY idempotency_key''',
        variables: <Variable<Object>>[
          Variable<String>('shift_open_funding:$sessionId'),
          Variable<String>('shift_close_transfer:$sessionId'),
        ],
      ).get();
      expect(transfers, hasLength(2));
      expect(
        transfers.any((row) =>
            row.data['from_location_id'] == fundingLocation &&
            row.data['to_location_id'] == drawerLocation &&
            row.data['amount'] == 100),
        isTrue,
      );
      expect(
        transfers.any((row) =>
            row.data['from_location_id'] == drawerLocation &&
            row.data['to_location_id'] == fundingLocation &&
            row.data['from_session_id'] == sessionId &&
            row.data['amount'] == 100),
        isTrue,
      );
      final auditActions = await database.customSelect(
        '''SELECT action FROM accounting_audit_log
           WHERE entity_type = 'cash_drawer' AND entity_id = ?
             AND action IN ('open_cash_drawer', 'close_cash_drawer')''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).get();
      expect(
        auditActions.map((row) => row.data['action']).toSet(),
        <Object?>{'open_cash_drawer', 'close_cash_drawer'},
      );
    },
  );
}
