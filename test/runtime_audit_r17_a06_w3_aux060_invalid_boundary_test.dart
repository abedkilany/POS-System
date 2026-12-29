import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'accounting mutation listener recovers from malformed cursor and persists delta boundary',
    () async {
      final directory =
          await Directory.systemTemp.createTemp('audit-r17-a06-aux060-');
      final databaseFile = File('${directory.path}/accounting-delta.sqlite');
      final fixture = await M03Fixture.open(
        file: databaseFile,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(() async {
        AccountingService.setMutationListener(null);
        await fixture.close();
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });

      SqliteMigrationManager.useDatabaseForTesting(fixture.database);
      await fixture.store.sync.ensureLoaded();
      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        'definitely-not-an-iso-timestamp',
      );

      var capture = Future<void>.value();
      AccountingService.setMutationListener(() {
        capture = fixture.store.sync.recordPhase8AccountingMutationForSync();
      });
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'R17-A06-AUX060',
        name: 'Malformed cursor boundary witness',
      );
      await capture;

      final delta = fixture.store.sync.changes.singleWhere(
        (change) => change.entityType == 'cash_accounting_delta',
      );
      expect(delta.storeId, fixture.store.runtime.identity.storeId);
      expect(delta.branchId, fixture.store.runtime.identity.branchId);
      expect(delta.storeEpoch, fixture.store.runtime.identity.storeEpoch);
      final collections = Map<String, dynamic>.from(
        delta.payload['collections'] as Map,
      );
      final costCenters = (collections['costCenters'] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList(growable: false);
      expect(
        costCenters.any((row) => row['code'] == 'R17-A06-AUX060'),
        isTrue,
      );
      expect(
        fixture.store.sync.queue.any(
          (item) => item.changeId == delta.id && item.status == 'pending',
        ),
        isTrue,
      );

      final cursor = LocalDatabaseService.getString(
        'phase8_accounting_sync_cursor_v1',
      );
      expect(cursor, isNot('definitely-not-an-iso-timestamp'));
      expect(DateTime.tryParse(cursor!), isNotNull);
      final durableEvent = await fixture.database.customSelect(
        'SELECT payload_json FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(delta.id)],
      ).getSingleOrNull();
      expect(durableEvent, isNotNull);
      expect(
        durableEvent!.read<String>('payload_json'),
        contains('R17-A06-AUX060'),
      );

      await fixture.close();
      await SqliteMigrationManager.resetForTesting();
      final reopened = VentioDriftDatabase(NativeDatabase(databaseFile));
      try {
        await reopened.initializeFoundation();
        final persistedEvent = await reopened.customSelect(
          'SELECT payload_json FROM sync_events WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(delta.id)],
        ).getSingle();
        expect(
          persistedEvent.read<String>('payload_json'),
          contains('R17-A06-AUX060'),
        );
        final persistedCursor = await reopened.customSelect(
          "SELECT value FROM settings WHERE key = 'phase8_accounting_sync_cursor_v1'",
        ).getSingle();
        expect(DateTime.tryParse(persistedCursor.read<String>('value')), isNotNull);
      } finally {
        await reopened.close();
      }
    },
  );
}
