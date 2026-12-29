import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _tableCount(VentioDriftDatabase database, String table) async {
  final row = await database.customSelect(
    'SELECT COUNT(*) AS count FROM $table',
  ).getSingle();
  return row.read<int>('count');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'failed startup accounting recovery leaves cache, durable outbox and cursor at their preimage',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux029-');
      final databaseFile = File('${directory.path}/startup-sync.sqlite');
      final fixture = await M03Fixture.open(
        file: databaseFile,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      final cursor = DateTime.utc(2026, 8, 19, 12);
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        cursor.toIso8601String(),
      );
      await fixture.database.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at, updated_at,
           store_id, branch_id, device_id)
        VALUES ('drawer-failure', 'DRAW-FAIL', 'Failure Recovery Drawer',
                'cash_drawer', 'acc_cash', 125, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(cursor.add(const Duration(minutes: 1)).toIso8601String()),
          Variable<String>(cursor.add(const Duration(minutes: 1)).toIso8601String()),
          Variable<String>(fixture.store.runtime.identity.storeId),
          Variable<String>(fixture.store.runtime.identity.branchId),
          Variable<String>(fixture.store.runtime.identity.deviceId),
        ],
      );

      final changesBefore = fixture.store.sync.changes
          .map((change) => change.toJson())
          .toList(growable: false);
      final queueBefore = fixture.store.sync.queue
          .map((item) => item.toJson())
          .toList(growable: false);
      final eventsBefore = await _tableCount(fixture.database, 'sync_events');
      final pendingBefore =
          await _tableCount(fixture.database, 'pending_sync_changes');
      final queueRowsBefore = await _tableCount(fixture.database, 'sync_queue');
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER r17_phase8_outbox_fault
        BEFORE INSERT ON pending_sync_changes
        WHEN NEW.entity_type = 'cash_accounting_delta'
        BEGIN SELECT RAISE(ABORT, 'r17 phase8 outbox write fault'); END
      ''');

      try {
        await expectLater(
          fixture.store.sync.recoverPhase8AccountingSyncAfterStartup(),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains('r17 phase8 outbox write fault'),
            ),
          ),
        );

        expect(
          fixture.store.sync.changes.map((change) => change.toJson()).toList(),
          equals(changesBefore),
        );
        expect(
          fixture.store.sync.queue.map((item) => item.toJson()).toList(),
          equals(queueBefore),
        );
        expect(
          await _tableCount(fixture.database, 'sync_events'),
          eventsBefore,
        );
        expect(
          await _tableCount(fixture.database, 'pending_sync_changes'),
          pendingBefore,
        );
        expect(
          await _tableCount(fixture.database, 'sync_queue'),
          queueRowsBefore,
        );
        expect(
          LocalDatabaseService.getString('phase8_accounting_sync_cursor_v1'),
          cursor.toIso8601String(),
        );
        final durableCursor = await fixture.database.customSelect(
          "SELECT value FROM settings WHERE key = 'phase8_accounting_sync_cursor_v1'",
        ).getSingle();
        expect(durableCursor.read<String>('value'), cursor.toIso8601String());
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER r17_phase8_outbox_fault',
        );
      }
    },
  );
}
