import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<List<String>> _deltaEventIds() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM sync_events WHERE entity_type = 'cash_accounting_delta' "
    'ORDER BY id',
  ).get();
  return rows.map((row) => row.read<String>('id')).toList(growable: false);
}

void main() {
  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  // AUD-T01C-M01-W3-AUX060-RETRY-IDEMPOTENCY
  test('replaying an unchanged accounting delta scan does not duplicate its event',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();
    final beforeEventIds = await _deltaEventIds();

    final captureCalls = <Future<void>>[];
    AccountingService.setMutationListener(() {
      captureCalls.add(store.sync.recordPhase8AccountingMutationForSync());
    });
    await AccountingService.createCashLocation(
      name: 'M01 W3 idempotent sync drawer',
      type: 'cash_drawer',
      code: 'M01-W3-AUX060-IDEMPOTENT',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    await Future.wait<void>(List<Future<void>>.of(captureCalls));

    final db = SqliteMigrationManager.database!;
    final location = await db.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M01-W3-AUX060-IDEMPOTENT' AND deleted_at = ''",
    ).getSingle();
    final locationId = location.read<String>('id');
    final firstEventIds = await _deltaEventIds();
    expect(firstEventIds, hasLength(beforeEventIds.length + 1));
    final firstEventRows = await db.customSelect(
      "SELECT id, payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    final capturedEvent = firstEventRows.singleWhere((row) {
      final payload = jsonDecode(row.read<String>('payload_json')) as Map;
      final locations = ((payload['collections'] as Map)['cashLocations'] as List)
          .whereType<Map>();
      return locations.any((item) => item['id'].toString() == locationId);
    });
    expect(firstEventIds, contains(capturedEvent.read<String>('id')));

    await store.sync.recordPhase8AccountingMutationForSync();
    final replayedEventIds = await _deltaEventIds();
    expect(replayedEventIds, firstEventIds);
  });
}
