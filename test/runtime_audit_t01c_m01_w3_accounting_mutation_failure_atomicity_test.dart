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

  // AUD-T01C-M01-W3-AUX060-FAILURE-ATOMICITY
  test('failed accounting sync capture preserves its persisted event cursor',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.sync.ensureLoaded();
    await store.sync.recoverPhase8AccountingSyncAfterStartup();
    final db = SqliteMigrationManager.database!;
    final initialDeltaCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).getSingle();
    final initialCursor = await db.customSelect(
      "SELECT value FROM settings "
      "WHERE key = 'phase8_accounting_sync_cursor_v1'",
    ).getSingle();
    await db.customStatement('''
      CREATE TRIGGER m01_w3_reject_accounting_sync_event
      BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'cash_accounting_delta'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 injected accounting sync failure');
      END
    ''');

    Future<void>? capture;
    AccountingService.setMutationListener(() {
      capture = store.sync.recordPhase8AccountingMutationForSync();
    });
    await AccountingService.createCashLocation(
      name: 'M01 W3 atomic sync drawer',
      type: 'cash_drawer',
      code: 'M01-W3-AUX060-ATOMIC',
      storeId: store.runtime.identity.storeId,
      branchId: store.runtime.identity.branchId,
    );
    expect(capture, isNotNull);
    await expectLater(
      capture!,
      throwsA(
        predicate<Object>(
          (error) =>
              error.toString().contains('M01 W3 injected accounting sync failure'),
        ),
      ),
    );

    final persistedLocation = await db.customSelect(
      "SELECT id FROM cash_locations "
      "WHERE code = 'M01-W3-AUX060-ATOMIC' AND deleted_at = ''",
    ).getSingle();
    expect(persistedLocation.read<String>('id'), isNotEmpty);
    final persistedDeltaCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).getSingle();
    expect(
      persistedDeltaCount.read<int>('count'),
      initialDeltaCount.read<int>('count'),
    );
    final persistedCursor = await db.customSelect(
      "SELECT value FROM settings "
      "WHERE key = 'phase8_accounting_sync_cursor_v1'",
    ).getSingle();
    expect(
      persistedCursor.read<String>('value'),
      initialCursor.read<String>('value'),
    );

    await db.customStatement(
      'DROP TRIGGER m01_w3_reject_accounting_sync_event',
    );
    await store.sync.recordPhase8AccountingMutationForSync();
    final recoveredEventRows = await db.customSelect(
      "SELECT id, payload_json FROM sync_events "
      "WHERE entity_type = 'cash_accounting_delta'",
    ).get();
    expect(recoveredEventRows, hasLength(initialDeltaCount.read<int>('count') + 1));
    final locationId = persistedLocation.read<String>('id');
    final recoveredEvent = recoveredEventRows.singleWhere((row) {
      final payload = jsonDecode(row.read<String>('payload_json')) as Map;
      final locations =
          ((payload['collections'] as Map)['cashLocations'] as List)
              .whereType<Map>();
      return locations.any((item) => item['id'].toString() == locationId);
    });
    expect(recoveredEvent.read<String>('id'), isNotEmpty);
    final recoveredCursor = await db.customSelect(
      "SELECT value FROM settings "
      "WHERE key = 'phase8_accounting_sync_cursor_v1'",
    ).getSingle();
    expect(recoveredCursor.read<String>('value'), isNot(initialCursor.read<String>('value')));
  });
}
