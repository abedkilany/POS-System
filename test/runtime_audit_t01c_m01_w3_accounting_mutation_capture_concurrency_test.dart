import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  // AUD-T01C-M01-W3-AUX060-CONCURRENCY
  test('overlapping accounting mutations both reach the persisted sync delta',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();

    final captureCalls = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captureCalls.add(store.sync.recordPhase8AccountingMutationForSync());
    });

    await Future.wait<void>(<Future<void>>[
      AccountingService.createCashLocation(
        name: 'M01 W3 concurrent delta A',
        type: 'cash_drawer',
        code: 'M01-W3-AUX060-A',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      ),
      AccountingService.createCashLocation(
        name: 'M01 W3 concurrent delta B',
        type: 'cash_drawer',
        code: 'M01-W3-AUX060-B',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      ),
    ]);
    await Future.wait<void>(List<Future<void>>.of(captureCalls));
    await store.sync.recordPhase8AccountingMutationForSync();

    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, code FROM cash_locations "
      "WHERE code IN ('M01-W3-AUX060-A', 'M01-W3-AUX060-B') "
      "AND deleted_at = '' ORDER BY code",
    ).get();
    expect(rows.map((row) => row.read<String>('code')).toList(), <String>[
      'M01-W3-AUX060-A',
      'M01-W3-AUX060-B',
    ]);

    final capturedLocations = store.sync.changes
        .where((change) => change.entityType == 'cash_accounting_delta')
        .expand((change) =>
            ((change.payload['collections'] as Map)['cashLocations'] as List))
        .whereType<Map>()
        .map((row) => row['id'].toString())
        .toSet();
    expect(capturedLocations, containsAll(<String>{
      rows[0].read<String>('id'),
      rows[1].read<String>('id'),
    }));

    final persistedState = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'sync_changes_v1'",
    ).getSingle();
    final persistedChanges = (jsonDecode(persistedState.read<String>('value'))
            as List<dynamic>)
        .whereType<Map>()
        .where((change) => change['entityType'] == 'cash_accounting_delta')
        .toList(growable: false);
    final persistedLocations = persistedChanges
        .expand((change) =>
            ((change['payload'] as Map)['collections'] as Map)['cashLocations']
                as List)
        .whereType<Map>()
        .map((row) => row['id'].toString())
        .toSet();
    expect(persistedLocations, containsAll(<String>{
      rows[0].read<String>('id'),
      rows[1].read<String>('id'),
    }));
  });
}
