import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test(
    'AUD-T01C-NEXT-A04-SYS-018 queue fault preserves preimage and retry commits once',
      () async {
    final databaseFile = File(
      '${Directory.systemTemp.path}/sys018-host-request-failure-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    var fixture = await M03Fixture.open(
      file: databaseFile,
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(() async {
      await fixture.close();
      if (databaseFile.existsSync()) await databaseFile.delete();
    });
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8787,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'r17-host-transfer-failure',
    ).save();
    await fixture.database.customStatement('''
      CREATE TRIGGER r17_fail_host_transfer_queue_write
      BEFORE INSERT ON sync_queue
      WHEN NEW.status = 'pending'
      BEGIN
        SELECT RAISE(ABORT, 'R17 injected host transfer queue failure');
      END;
    ''');

    await expectLater(
      fixture.store.sync.requestHostTransfer(
        reason: 'R17 queue failure boundary',
      ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'R17 injected host transfer queue failure',
            ),
          ),
        ),
    );

      final requestRows = await fixture.database
          .customSelect(
            'SELECT value FROM local_key_values WHERE key = ?',
      variables: const <Variable<Object>>[
        Variable<String>('host_transfer_request_v1'),
      ],
          )
          .get();
      final durableEvents = await fixture.database
          .customSelect(
            "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND operation = 'request'",
          )
          .get();
      final durableQueue = await fixture.database
          .customSelect("SELECT id FROM sync_queue WHERE status = 'pending'")
          .get();

      expect(requestRows, isEmpty);
      expect(
        LocalDatabaseService.getString('host_transfer_request_v1'),
        isNull,
      );
      expect(durableEvents, isEmpty);
      expect(durableQueue, isEmpty);
      expect(
        fixture.store.sync.changes.where(
      (change) =>
          change.entityType == 'host_transfer' &&
          change.operation == 'request',
        ),
        isEmpty,
    );
      expect(fixture.store.sync.pendingQueue, isEmpty);
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS r17_fail_host_transfer_queue_write',
      );
      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        preserveExistingIdentity: true,
      );
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(fixture.store.sync.pendingHostTransferRequest, isNull);
      expect(fixture.store.sync.pendingQueue, isEmpty);
      await fixture.store.sync.requestHostTransfer(
        reason: 'R17 queue failure boundary',
      );
      final retriedRequest = fixture.store.sync.pendingHostTransferRequest!;
      expect(retriedRequest['status'], 'pending');
      expect(retriedRequest['requestId'], isNotEmpty);
      final retriedEvents = await fixture.database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'host_transfer' AND operation = 'request'",
      ).get();
      final retriedQueue = await fixture.database.customSelect(
        "SELECT id FROM sync_queue WHERE status = 'pending'",
      ).get();
      expect(retriedEvents, hasLength(1));
      expect(retriedQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
    final settingsActions = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final requestHostTransfer = settingsActions.substring(
      settingsActions.indexOf('Future<void> _requestHostTransfer()'),
      settingsActions.indexOf('Future<void> _approveHostTransferFromUi()'),
    );
      expect(
        requestHostTransfer,
        contains('widget.store.sync.requestHostTransfer('),
      );
    },
  );
}
