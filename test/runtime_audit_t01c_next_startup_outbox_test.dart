import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

// Preserve the injected outbox failure witness under the T01 indexed path.
import 'runtime_audit_r17_a06_w3_aux029_failure_atomicity_test.dart' as failure;
import 'runtime_audit_t01c_m03_fixture.dart';

Future<int> _rowCount(M03Fixture fixture, String table) async =>
    (await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM $table',
    ).getSingle()).read<int>('count');

void main() {
  failure.main();

  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'AUD-T01C-NEXT-AUX-029 failure retry publishes one coherent startup outbox batch',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('t01c_aux029_retry_');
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

      final rowUpdatedAt = DateTime.now().toUtc();
      final cursor = rowUpdatedAt.subtract(const Duration(hours: 1));
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        cursor.toIso8601String(),
      );
      await fixture.database.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at, updated_at,
           store_id, branch_id, device_id)
        VALUES ('drawer-retry', 'DRAW-RETRY', 'Retry Recovery Drawer',
                'cash_drawer', 'acc_cash', 125, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(rowUpdatedAt.toIso8601String()),
          Variable<String>(rowUpdatedAt.toIso8601String()),
          Variable<String>(fixture.store.runtime.identity.storeId),
          Variable<String>(fixture.store.runtime.identity.branchId),
          Variable<String>(fixture.store.runtime.identity.deviceId),
        ],
      );
      final changesBefore = fixture.store.sync.changes
          .map((change) => change.toJson())
          .toList(growable: false);
      final queueBefore = await _rowCount(fixture, 'sync_queue');
      final eventsBefore = await _rowCount(fixture, 'sync_events');
      final pendingBefore = await _rowCount(fixture, 'pending_sync_changes');

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER t01c_aux029_reject_outbox
        BEFORE INSERT ON pending_sync_changes
        WHEN NEW.entity_type = 'cash_accounting_delta'
        BEGIN SELECT RAISE(ABORT, 'T01C AUX-029 late outbox failure'); END
      ''');
      try {
        await expectLater(
          fixture.store.sync.recoverPhase8AccountingSyncAfterStartup(),
          throwsA(predicate<Object>(
            (error) => error.toString().contains('T01C AUX-029 late outbox failure'),
          )),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS t01c_aux029_reject_outbox',
        );
      }

      expect(
        fixture.store.sync.changes.map((change) => change.toJson()).toList(),
        changesBefore,
      );
      expect(await _rowCount(fixture, 'sync_queue'), queueBefore);
      expect(await _rowCount(fixture, 'sync_events'), eventsBefore);
      expect(await _rowCount(fixture, 'pending_sync_changes'), pendingBefore);
      expect(
        LocalDatabaseService.getString('phase8_accounting_sync_cursor_v1'),
        cursor.toIso8601String(),
      );
      final cursorAfterFailure = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'phase8_accounting_sync_cursor_v1'",
      ).getSingle();
      expect(cursorAfterFailure.read<String>('value'), cursor.toIso8601String());

      await fixture.store.sync.recoverPhase8AccountingSyncAfterStartup();
      final deltaRows = await fixture.database.customSelect(
        "SELECT entity_type, payload_json FROM pending_sync_changes WHERE entity_type = 'cash_accounting_delta'",
      ).get();
      expect(deltaRows, hasLength(1));
      final payload = jsonDecode(
        deltaRows.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      final collections = payload['collections'] as Map<String, dynamic>;
      final cashLocations = collections['cashLocations'] as List<dynamic>;
      expect(
        cashLocations.map((row) => (row as Map<String, dynamic>)['id']),
        contains('drawer-retry'),
      );
      expect(
        fixture.store.sync.changes,
        hasLength(changesBefore.length + 1),
      );
      expect(await _rowCount(fixture, 'sync_queue'), queueBefore + 1);
      expect(await _rowCount(fixture, 'sync_events'), eventsBefore + 1);
      expect(await _rowCount(fixture, 'pending_sync_changes'), pendingBefore + 1);
      final durableCursor = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'phase8_accounting_sync_cursor_v1'",
      ).getSingle();
      expect(DateTime.parse(durableCursor.read<String>('value')).isAfter(cursor), isTrue);
    },
  );
}
