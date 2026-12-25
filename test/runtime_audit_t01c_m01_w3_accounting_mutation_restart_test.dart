import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  // AUD-T01C-M01-W3-AUX060-RESTART
  test('accounting sync event survives reopening the SQLite store', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();

    final captureCalls = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captureCalls.add(store.sync.recordPhase8AccountingMutationForSync());
    });
    await AccountingService.createCashLocation(
      name: 'M01 W3 restart sync drawer',
      type: 'cash_drawer',
      code: 'M01-W3-AUX060-RESTART',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    await Future.wait<void>(List<Future<void>>.of(captureCalls));

    final db = SqliteMigrationManager.database!;
    final location = await db.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M01-W3-AUX060-RESTART' AND deleted_at = ''",
    ).getSingle();
    final locationId = location.read<String>('id');
    final capturedDeltas = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .toList(growable: false);
    expect(capturedDeltas, isNotEmpty);
    final matchingDelta = capturedDeltas.singleWhere((change) =>
        ((change.payload['collections'] as Map)['cashLocations'] as List)
            .whereType<Map>()
            .any((row) => row['id'].toString() == locationId));
    final eventId = matchingDelta.id;

    await support.shutdownPhase5SqliteStoreForTesting();
    final reopened = await SqliteMigrationManager
        .initializeFromExistingSqliteIfValidated();
    final reopenedDb = SqliteMigrationManager.database;
    if (!reopened.sqliteFoundationReady || reopenedDb == null) {
      throw StateError('The isolated accounting sync database did not reopen.');
    }
    await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDb);
    await LocalDatabaseService.initialize();

    final persistedEvent = await reopenedDb.customSelect(
      'SELECT entity_type, payload_json FROM sync_events WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(eventId)],
    ).getSingle();
    expect(persistedEvent.read<String>('entity_type'), 'cash_accounting_delta');
    final payload = jsonDecode(persistedEvent.read<String>('payload_json')) as Map;
    final persistedLocations = ((payload['collections'] as Map)['cashLocations']
            as List)
        .whereType<Map>()
        .map((row) => row['id'].toString())
        .toSet();
    expect(persistedLocations, contains(locationId));
  });
}
