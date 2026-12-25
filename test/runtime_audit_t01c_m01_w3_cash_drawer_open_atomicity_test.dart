import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M01-W3-CSH001-FA opening drawer rolls back when session insert fails',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final database = SqliteMigrationManager.database!;
      const locationCode = 'M01-W3-OPEN-ATOMIC';
      await AccountingService.createCashLocation(
        name: 'M01 W3 opening atomicity drawer',
        type: 'cash_drawer',
        code: locationCode,
        isDefault: false,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: '',
        createdBy: 'M01 W3 audit owner',
      );
      final location = await database.customSelect(
        "SELECT id, device_id FROM cash_locations WHERE code = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>(locationCode),
        ],
      ).getSingle();
      final locationId = location.read<String>('id');
      final deviceBefore = location.read<String>('device_id');

      await database.customStatement('''
        CREATE TRIGGER m01_w3_reject_drawer_session_open
        BEFORE INSERT ON cash_drawer_sessions
        WHEN NEW.cash_location_id = '$locationId'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W3 injected drawer session insert failure');
        END
      ''');

      await expectLater(
        AccountingService.openCashDrawer(
          authorization: store,
          drawerNo: 'M01 W3 atomic drawer',
          openingBalance: 25,
          cashLocationId: locationId,
          openedBy: 'M01 W3 audit owner',
          openedByUserId: store.security.activeUser!.id,
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
          deviceId: store.sync.deviceId,
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'M01 W3 injected drawer session insert failure',
            ),
          ),
        ),
      );

      final persistedLocation = await database.customSelect(
        'SELECT device_id FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      final sessions = await database.customSelect(
        'SELECT COUNT(*) AS n FROM cash_drawer_sessions WHERE cash_location_id = ?',
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      expect(persistedLocation.read<String>('device_id'), deviceBefore);
      expect(sessions.read<int>('n'), 0);
    },
  );
}
