import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/print_settings.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-M02-W2-SET-012-RI-01 repeated print settings save records both effects',
      () async {
    final AppStore store = await support.readyPhase5SqliteStore();
    final initial = store.runtime.profile;
    const document = PrintDocumentSettings(
      format: PrintPaperFormats.mm58,
      printerId: 'm02-w2-fixture-printer',
      directPrint: true,
      copies: 2,
    );
    final documents = <String, PrintDocumentSettings>{
      ...initial.printSettings.documents,
      PrintDocumentKeys.salesInvoice: document,
    };
    final desired = initial.copyWith(
      printSettings: initial.printSettings.copyWith(documents: documents),
    );
    final db = SqliteMigrationManager.database!;
    final settingRowsBefore = await db.customSelect(
      "SELECT COUNT(*) AS n FROM local_key_values "
      "WHERE key = 'store_profile_v5'",
    ).getSingle();
    final syncEventsBefore = await db.customSelect(
      "SELECT COUNT(*) AS n FROM sync_events "
      "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
      "AND operation = 'update'",
    ).getSingle();

    await store.runtime.updateStoreProfile(desired);
    await store.runtime.updateStoreProfile(desired);

    final current = store.runtime.profile.printSettings
        .forDocument(PrintDocumentKeys.salesInvoice);
    expect(current.format, document.format);
    expect(current.printerId, document.printerId);
    expect(current.directPrint, isTrue);
    expect(current.copies, 2);
    final settingRowsAfter = await db.customSelect(
      "SELECT COUNT(*) AS n FROM local_key_values "
      "WHERE key = 'store_profile_v5'",
    ).getSingle();
    final syncEventsAfter = await db.customSelect(
      "SELECT COUNT(*) AS n FROM sync_events "
      "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
      "AND operation = 'update'",
    ).getSingle();
    expect(
      settingRowsAfter.read<int>('n'),
      settingRowsBefore.read<int>('n'),
    );
    expect(
      syncEventsAfter.read<int>('n') - syncEventsBefore.read<int>('n'),
      2,
      reason: 'the current owner appends one sync event for each repeated save',
    );
    final storedRow = await db.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
    ).getSingle();
    final storedJson = storedRow.read<String>('value');
    final typedStoredRow = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    expect(typedStoredRow.read<String>('value'), storedJson);
    final stored = jsonDecode(storedJson)
        as Map<String, dynamic>;
    final storedPrint = stored['printSettings'] as Map<String, dynamic>;
    final storedDocuments = storedPrint['documents'] as Map<String, dynamic>;
    final storedInvoice = storedDocuments[PrintDocumentKeys.salesInvoice]
        as Map<String, dynamic>;
    expect(storedInvoice['format'], document.format);
    expect(storedInvoice['printerId'], document.printerId);
    expect(storedInvoice['directPrint'], isTrue);
    expect(storedInvoice['copies'], 2);
    final events = await db.customSelect(
      "SELECT id, payload_json, is_synced FROM sync_events "
      "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
      "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
    ).get();
    expect(events, hasLength(2));
    for (final event in events) {
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      final eventSettings = payload['printSettings'] as Map<String, dynamic>;
      final eventDocuments = eventSettings['documents'] as Map<String, dynamic>;
      final eventInvoice = eventDocuments[PrintDocumentKeys.salesInvoice]
          as Map<String, dynamic>;
      expect(eventInvoice['format'], document.format);
      expect(eventInvoice['printerId'], document.printerId);
      expect(eventInvoice['directPrint'], isTrue);
      expect(eventInvoice['copies'], 2);
      final eventId = event.read<String>('id');
      final pendingRows = await db.customSelect(
        'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[Variable<String>(eventId)],
      ).getSingle();
      final queueRows = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(eventId)],
      ).getSingle();
      final expectedPending = event.read<int>('is_synced') == 0 ? 1 : 0;
      expect(pendingRows.read<int>('n'), expectedPending);
      expect(queueRows.read<int>('n'), expectedPending);
    }
    expect(events.map((event) => event.read<String>('id')).toSet(), hasLength(2));
  });

  test(
    'AUD-T01C-M02-W2-SET-012-FA-01 failed print profile save leaves cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final beforeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeMirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final beforeProfile =
          jsonDecode(beforeRow.read<String>('value')) as Map<String, dynamic>;
      final beforeMirror =
          jsonDecode(beforeMirrorRow.read<String>('value'))
              as Map<String, dynamic>;
      final desired = store.runtime.profile.copyWith(
        printSettings: store.runtime.profile.printSettings.copyWith(
          documents: <String, PrintDocumentSettings>{
            ...store.runtime.profile.printSettings.documents,
            PrintDocumentKeys.salesInvoice: const PrintDocumentSettings(
              format: PrintPaperFormats.mm58,
              printerId: 'm02-w2-failed-save-printer',
              directPrint: true,
              copies: 3,
            ),
          },
        ),
      );
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      final changesBefore = store.sync.changes.length;
      await db.customStatement('''
        CREATE TRIGGER w2_reject_print_profile_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected print profile failure');
        END
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(desired),
          throwsA(anything),
        );
        expect(
          store.runtime.profile.printSettings
              .forDocument(PrintDocumentKeys.salesInvoice)
              .printerId,
          'm02-w2-failed-save-printer',
        );
        final afterRow = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'store_profile_v5'",
        ).getSingle();
        final afterProfile =
            jsonDecode(afterRow.read<String>('value')) as Map<String, dynamic>;
        expect(afterProfile, beforeProfile);
        final afterMirrorRow = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
        ).getSingle();
        expect(
          jsonDecode(afterMirrorRow.read<String>('value')),
          beforeMirror,
        );
        final eventsAfter = await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
          "AND operation = 'update'",
        ).getSingle();
        expect(
          eventsAfter.read<int>('n') - eventsBefore.read<int>('n'),
          1,
          reason:
              'the independent sync outbox write completes despite the profile insert failure',
        );
        final stagedInMemory = store.sync.changes.skip(changesBefore).where(
              (change) =>
                  change.entityType == 'store_profile' &&
                  change.entityId == 'store' &&
                  change.operation == 'update',
            );
        expect(stagedInMemory, hasLength(1));
        final durableEvent = await db.customSelect(
          'SELECT id, payload_json, is_synced FROM sync_events WHERE id = ?',
          variables: <Variable<Object>>[
            Variable<String>(stagedInMemory.single.id),
          ],
        ).getSingle();
        final eventPayload =
            jsonDecode(durableEvent.read<String>('payload_json'))
                as Map<String, dynamic>;
        final eventPrint = eventPayload['printSettings'] as Map<String, dynamic>;
        final eventDocuments = eventPrint['documents'] as Map<String, dynamic>;
        final eventInvoice = eventDocuments[PrintDocumentKeys.salesInvoice]
            as Map<String, dynamic>;
        expect(eventInvoice['printerId'], 'm02-w2-failed-save-printer');
        expect(eventInvoice['copies'], 3);
        final pendingRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(durableEvent.read<String>('id')),
          ],
        ).getSingle();
        expect(
          pendingRows.read<int>('n'),
          durableEvent.read<int>('is_synced') == 0 ? 1 : 0,
        );
        final queueRows = await db.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(durableEvent.read<String>('id')),
          ],
        ).getSingle();
        expect(
          queueRows.read<int>('n'),
          durableEvent.read<int>('is_synced') == 0 ? 1 : 0,
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_print_profile_write',
        );
      }
    },
  );
}
