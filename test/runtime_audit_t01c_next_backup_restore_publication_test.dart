import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/backup_restore_intent_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';
import 'helpers/dart_library_source.dart';

class _R18ControlledRestorePeer implements SecurePeerSession {
  _R18ControlledRestorePeer({
    required this.manifest,
    required this.chunks,
    this.onAcknowledgement,
  });

  final Map<String, dynamic> manifest;
  final List<Map<String, dynamic>> chunks;
  final Future<void> Function()? onAcknowledgement;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];
  final acknowledgements = <Map<String, dynamic>>[];

  @override
  String get transportType => 'r18-restore-controlled-peer';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') {
      throw StateError('Unexpected R18 restore peer frame: $type');
    }
    requests.add(Map<String, dynamic>.from(payload));
    final kind = payload['requestKind']?.toString() ?? '';
    late final Map<String, dynamic> response;
    switch (kind) {
      case 'direct_client_snapshot_manifest':
        response = manifest;
        break;
      case 'direct_client_snapshot_chunk':
        final index = (payload['index'] as num).toInt();
        response = <String, dynamic>{
          'index': index,
          'totalChunks': chunks.length,
          'chunk': chunks[index],
        };
        break;
      case 'direct_client_ack':
        await onAcknowledgement?.call();
        acknowledgements.add(Map<String, dynamic>.from(payload));
        response = const <String, dynamic>{'accepted': true};
        break;
      default:
        throw StateError('Unexpected R18 restore request kind: $kind');
    }
    _messages.add(<String, dynamic>{
      'type': 'direct_response',
      'requestId': payload['requestId'],
      'ok': true,
      ...response,
    });
  }

  @override
  Future<void> close() => _messages.close();
}

Future<void> _authorizeMerge(M03Fixture fixture) async {
  expect(
    await fixture.store.security.authorizeSensitiveAction(
      action: SensitiveAction.backupRestore,
      password: M03Fixture.ownerPassword,
    ),
    isTrue,
  );
}

Future<int> _eventCount(M03Fixture fixture, String customerId) async {
  final row = await fixture.database.customSelect(
    "SELECT COUNT(*) AS count FROM sync_events "
    "WHERE entity_type = 'customer' AND entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<int>('count');
}

Future<int> _queueCount(M03Fixture fixture, String customerId) async {
  final row = await fixture.database.customSelect(
    'SELECT COUNT(*) AS count FROM sync_queue q '
    'INNER JOIN sync_events e ON e.id = q.change_id '
    "WHERE e.entity_type = 'customer' AND e.entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<int>('count');
}

Future<int> _syncSequence(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    "SELECT value FROM migration_meta WHERE key = 'sync_sequence_v1'",
  ).getSingleOrNull();
  return int.tryParse(row?.read<String>('value') ?? '') ?? 0;
}

Future<int> _restoreEventCount(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    "SELECT COUNT(*) AS count FROM sync_events "
    "WHERE entity_type = 'system' AND operation = 'restore_snapshot_ready'",
  ).getSingle();
  return row.read<int>('count');
}

Future<String> _localScalar(M03Fixture fixture, String key) async {
  final row = await fixture.database.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return row.read<String>('value');
}

Future<({Map<String, dynamic> manifest, Map<String, dynamic> payload})>
    _readHostSnapshot(
  M03Fixture fixture,
  DirectHostSyncEndpoint endpoint,
  String deviceId,
) async {
  final manifest = await endpoint.handleRequest(
    'direct_client_snapshot_manifest',
    <String, dynamic>{'deviceId': deviceId},
  );
  final chunkCount = (manifest['totalChunks'] as num).toInt();
  final chunks = <Map<String, dynamic>>[];
  for (var index = 0; index < chunkCount; index++) {
    final response = await endpoint.handleRequest(
      'direct_client_snapshot_chunk',
      <String, dynamic>{
        'deviceId': deviceId,
        'index': index,
        'jobId': manifest['jobId'],
      },
    );
    chunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
  }
  return (
    manifest: Map<String, dynamic>.from(manifest),
    payload: fixture.store.sync.snapshotPayloadFromChunks(chunks),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R18 SYS-002.retry_idempotency: scoped restore receipt is guarded and excluded from portable backup data',
    () {
      final recoverySource = File(
        'lib/data/app_store_recovery_import.dart',
      ).readAsStringSync();
      final restoreBoundary = extractDartMethodSource(
        recoverySource,
        'Future<void> importBackupJson(',
      );
      final settingsSource = File(
        'lib/features/settings/settings_page_backup.dart',
      ).readAsStringSync();
      final importRoute = extractDartMethodSource(
        settingsSource,
        'static Future<void> importBackupFile(',
      );
      final backupSource = File(
        'lib/data/app_store_backup_recovery.dart',
      ).readAsStringSync();

      final permissionRead = restoreBoundary.indexOf(
        'store.requirePermission(AppPermission.backupRestore)',
      );
      final sensitiveRead = restoreBoundary.indexOf(
        'store._requireSensitiveActionAuthorization(SensitiveAction.backupRestore)',
      );
      final receiptRead = restoreBoundary.indexOf(
        '_backupRestoreReceiptFromSqlite(',
      );
      expect(permissionRead, greaterThanOrEqualTo(0));
      expect(sensitiveRead, greaterThan(permissionRead));
      expect(receiptRead, greaterThan(sensitiveRead));
      expect(
        restoreBoundary.indexOf('await db.transaction(() async {'),
        lessThan(receiptRead),
      );
      expect(
        restoreBoundary,
        contains('LocalDatabaseService.runSqliteAuthoritativeTransaction'),
      );
      expect(
        restoreBoundary,
        contains('_backupRestoreIntentReceiptsFromSqlite(db)'),
      );
      expect(restoreBoundary, contains('pending archive selection'));
      expect(restoreBoundary, contains('BackupRestoreIntentService.pendingKey'));
      expect(restoreBoundary, contains('_backupRestoreIntentReceiptsKey'));
      expect(restoreBoundary, contains('AppStore._hostSnapshotGenerationKey'));
      final scopeValidator = extractDartMethodSource(
        recoverySource,
        'Future<void> _validateBackupRestoreReceiptScope(',
      );
      for (final field in <String>[
        'storeId',
        'branchId',
        'deviceId',
        'deviceRole',
        'actorId',
      ]) {
        expect(scopeValidator, contains("'$field':"));
      }
      expect(scopeValidator, contains('Restore intent was superseded'));
      expect(importRoute, contains('BackupRestoreIntentService.prepare('));
      expect(importRoute, contains('restoreIntentId: restoreIntentId'));
      expect(importRoute, contains('BackupRestoreIntentService.complete(restoreIntentId)'));
      expect(backupSource, contains('BackupRestoreIntentService.pendingKey'));
      expect(backupSource, contains('_backupRestoreIntentReceiptsKey'));
    },
  );

  test(
    'R18 SYS-003.retry_idempotency: same selected-customer merge keeps one durable update on replay',
    () async {
      final root = await Directory.systemTemp.createTemp('r18-sys003-replay-');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/store.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
      );
      const customerId = 'r17-a05-sys003-merge-retry-customer';
      const untouchedProductId = 'r18-a05-sys003-unrelated-product';
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: untouchedProductId,
          code: 'R18-SYS003-UNTOUCHED',
          name: 'Unrelated product stays local',
          price: 33,
          cost: 17,
          stock: 4,
          category: 'SYS-003 unrelated domain',
        ),
      );
      await fixture.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Local customer before merge',
          phone: '555-0301',
          address: 'Local address',
        ),
      );
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );

      final decoded = jsonDecode(
        await fixture.store.recovery.exportBackupJson(),
      ) as Map<String, dynamic>;
      final incomingRows = decoded['customers'] as List<dynamic>;
      final incoming = Map<String, dynamic>.from(
        incomingRows.singleWhere(
          (row) => (row as Map<String, dynamic>)['id'] == customerId,
        ) as Map,
      );
      // The merge contract uses customer ID plus updatedAt as its replay
      // boundary. A future source timestamp makes the first merge observable;
      // the exact same payload is stale after that commit.
      incoming['name'] = 'Incoming customer merge candidate';
      incoming['phone'] = '555-0302';
      incoming['address'] = 'Merged customer address';
      incoming['updatedAt'] = '2099-04-05T06:07:08.000Z';
      incomingRows[incomingRows.indexWhere(
        (row) => (row as Map<String, dynamic>)['id'] == customerId,
      )] = incoming;
      final sameMergeJson = jsonEncode(decoded);
      const selectedSections = <String>{'customers'};

      final eventsBefore = await _eventCount(fixture, customerId);
      final queueBefore = await _queueCount(fixture, customerId);
      final sequenceBefore = await _syncSequence(fixture);

      await _authorizeMerge(fixture);
      await fixture.store.recovery.mergeBackupJson(
        sameMergeJson,
        selectedSectionIds: selectedSections,
      );
      final eventsAfterFirst = await _eventCount(fixture, customerId);
      final queueAfterFirst = await _queueCount(fixture, customerId);
      final sequenceAfterFirst = await _syncSequence(fixture);

      await _authorizeMerge(fixture);
      await fixture.store.recovery.mergeBackupJson(
        sameMergeJson,
        selectedSectionIds: selectedSections,
      );
      final eventsAfterReplay = await _eventCount(fixture, customerId);
      final queueAfterReplay = await _queueCount(fixture, customerId);
      final sequenceAfterReplay = await _syncSequence(fixture);

      expect(eventsAfterFirst, eventsBefore + 1);
      expect(queueAfterFirst, queueBefore + 1);
      expect(sequenceAfterFirst, sequenceBefore + 1);
      expect(eventsAfterReplay, eventsAfterFirst);
      expect(queueAfterReplay, queueAfterFirst);
      expect(sequenceAfterReplay, sequenceAfterFirst);
      expect(
        fixture.store.commerce.customers
            .where((customer) => customer.id == customerId),
        hasLength(1),
      );
      expect(
        fixture.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Incoming customer merge candidate',
      );
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        durableCustomers.where((customer) => customer.id == customerId),
        hasLength(1),
      );
      final durable = durableCustomers.singleWhere(
        (customer) => customer.id == customerId,
      );
      expect(durable.name, 'Incoming customer merge candidate');
      expect(durable.phone, '555-0302');
      expect(durable.address, 'Merged customer address');
      expect(durable.updatedAt.toUtc(), DateTime.parse('2099-04-05T06:07:08.000Z'));
      expect(
        fixture.store.catalog.productById(untouchedProductId)?.name,
        'Unrelated product stays local',
      );

      await fixture.close();
      fixture = await M03Fixture.open(
        file: file,
        secureStorageValues: secureValues,
        preserveExistingIdentity: true,
      );
      final reopenedCustomers = await BusinessSqliteStore.readCustomers(
        fixture.database,
      );
      expect(
        reopenedCustomers.where((customer) => customer.id == customerId),
        hasLength(1),
      );
      final reopenedCustomer = reopenedCustomers.singleWhere(
        (customer) => customer.id == customerId,
      );
      expect(reopenedCustomer.name, 'Incoming customer merge candidate');
      expect(reopenedCustomer.phone, '555-0302');
      expect(reopenedCustomer.address, 'Merged customer address');
      expect(
        reopenedCustomer.updatedAt.toUtc(),
        DateTime.parse('2099-04-05T06:07:08.000Z'),
      );
      final reopenedProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(
        reopenedProducts.singleWhere((product) => product.id == untouchedProductId)
            .name,
        'Unrelated product stays local',
      );

      // This is the native selected-customer API contract. No Settings merge
      // route is indexed, and this witness does not invent one. The API does
      // not take a request ID; replay suppression follows customer identity
      // and the committed updatedAt watermark.
      //
      // This scoped witness covers SYS-003.retry_idempotency only. It does not
      // claim that general backup imports have a durable restore intent or
      // that an actual Direct peer applied/acknowledged the Host generation.
    },
  );

  test(
    'R18 AUX-070 failure visibility: completed local restore reports an unconfirmed Direct peer delivery',
    () async {
      final fixture = await M03Fixture.open();
      const productId = 'r18-a05-aux070-visible-product';
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: 'r18-a05-aux070-visible-peer',
        setupComplete: true,
      ).save();
      await _authorizeMerge(fixture);
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-VISIBLE',
          name: 'Archived value',
          price: 41,
          cost: 23,
          stock: 0,
          category: 'R18 restore witness',
        ),
      );
      final backup = await fixture.store.recovery.exportBackupJson();
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-VISIBLE',
          name: 'Live value',
          price: 41,
          cost: 23,
          stock: 0,
          category: 'R18 restore witness',
        ),
      );

      await _authorizeMerge(fixture);
      await fixture.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final publication = await SettingsBackupActions
          .publishImportedSnapshotToActiveTransportWithStatus(
        fixture.store,
        runActiveSync: () async => const UnifiedSyncResult(
          ok: false,
          message: 'controlled Direct peer delivery failure',
        ),
      );

      expect(publication, isNotNull);
      expect(publication!.ok, isFalse);
      expect(publication.message, contains('controlled Direct peer delivery failure'));
      expect(fixture.store.catalog.productById(productId)?.name, 'Archived value');
      final durableProducts = await BusinessSqliteStore.readProducts(
        fixture.database,
      );
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Archived value',
      );
      // This proves the local import and visible failed publication result.
      // It does not claim that a real peer received or acknowledged a snapshot.
    },
  );

  test(
    'R18 AUX-070.retry_idempotency / SYS-002.retry_idempotency / AUX-070.sync: restore intent publishes once and a new selection remains independent',
    () async {
      const productId = 'r18-a05-aux070-receiving-product';
      final root = await Directory.systemTemp.createTemp('r18-aux070-intent-');
      addTearDown(() => root.delete(recursive: true));
      final hostFile = File('${root.path}/host.sqlite');
      final hostSecureValues = <String, String>{};
      var host = await M03Fixture.open(
        file: hostFile,
        secureStorageValues: hostSecureValues,
      );
      await host.store.runtime.updateIdentityDuringSetup(
        host.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      final hostDeviceId = host.store.runtime.identity.deviceId;
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-RECEIVER',
          name: 'Archived restore value',
          price: 47,
          cost: 29,
          stock: 0,
          category: 'R18 controlled receive witness',
        ),
      );
      final backup = await host.store.recovery.exportBackupJson();
      const unselectedCustomerId = 'r18-a05-sys002-unselected-customer';
      await host.store.commerce.addOrUpdateCustomer(
        Customer(
          id: unselectedCustomerId,
          name: 'Live unselected customer',
          phone: '555-0182',
          address: 'Must survive products-only restore',
        ),
      );
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-RECEIVER',
          name: 'Live pre-restore value',
          price: 47,
          cost: 29,
          stock: 0,
          category: 'R18 controlled receive witness',
        ),
      );
      await _authorizeMerge(host);
      const selectedProducts = <String>{'products'};
      final restoreIntentId = await BackupRestoreIntentService.prepare(
        backup,
        selectedProducts,
      );
      await host.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: selectedProducts,
        restoreIntentId: restoreIntentId,
      );
      final hostDurableProducts = await BusinessSqliteStore.readProducts(
        host.database,
      );
      expect(
        hostDurableProducts.singleWhere((product) => product.id == productId).name,
        'Archived restore value',
      );
      expect(
        hostDurableProducts.where((product) => product.id == productId),
        hasLength(1),
      );
      expect(
        (await BusinessSqliteStore.readCustomers(host.database))
            .singleWhere((customer) => customer.id == unselectedCustomerId)
            .name,
        'Live unselected customer',
      );
      final firstGeneration = await _localScalar(
        host,
        'host_snapshot_generation_v1',
      );
      final firstCommandId = await _localScalar(
        host,
        'host_restore_command_id_v1',
      );
      final firstEventCount = await _restoreEventCount(host);
      expect(firstGeneration, isNotEmpty);
      expect(firstCommandId, contains(firstGeneration));
      expect(firstEventCount, 1);

      await host.close();
      host = await M03Fixture.open(
        file: hostFile,
        secureStorageValues: hostSecureValues,
        preserveExistingIdentity: true,
      );
      expect(
        await BackupRestoreIntentService.prepare(backup, selectedProducts),
        restoreIntentId,
      );
      await _authorizeMerge(host);
      await host.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: selectedProducts,
        restoreIntentId: restoreIntentId,
      );
      expect(
        await _localScalar(host, 'host_snapshot_generation_v1'),
        firstGeneration,
      );
      expect(
        await _localScalar(host, 'host_restore_command_id_v1'),
        firstCommandId,
      );
      expect(await _restoreEventCount(host), firstEventCount);
      final receiptMap = jsonDecode(await _localScalar(
        host,
        BackupRestoreIntentService.receiptKey,
      )) as Map<String, dynamic>;
      final receipt = Map<String, dynamic>.from(
        receiptMap[restoreIntentId] as Map,
      );
      expect(
        receipt['fingerprint'],
        BackupRestoreIntentService.fingerprint(backup, selectedProducts),
      );
      expect(receipt['sections'], <String>['products']);
      expect(receipt['snapshotGeneration'], firstGeneration);
      expect(receipt['restoreCommandId'], firstCommandId);
      expect(receipt['publicationState'], 'local_ready');
      expect(receipt['storeId'], host.store.runtime.identity.storeId);
      expect(receipt['branchId'], host.store.runtime.identity.branchId);
      expect(receipt['deviceId'], host.store.runtime.identity.deviceId);
      expect(receipt['deviceRole'], DeviceRole.host.name);
      expect(receipt['actorId'], host.store.security.activeUser?.id);

      final originalIdentity = host.store.runtime.identity;
      await host.store.runtime.updateIdentityDuringSetup(
        originalIdentity.copyWith(branchId: 'BR-R18-RESTORE-MISMATCH'),
      );
      Object? scopeMismatch;
      try {
        await host.store.recovery.importBackupJson(
          backup,
          selectedSectionIds: selectedProducts,
          restoreIntentId: restoreIntentId,
        );
      } catch (error) {
        scopeMismatch = error;
      }
      expect(scopeMismatch, isNotNull);
      expect(
        scopeMismatch.toString(),
        contains('Restore intent scope mismatch for branchId.'),
      );
      expect(await _restoreEventCount(host), firstEventCount);
      await host.store.runtime.updateIdentityDuringSetup(originalIdentity);

      await BackupRestoreIntentService.complete(restoreIntentId);
      final nextIntentId = await BackupRestoreIntentService.prepare(
        backup,
        selectedProducts,
      );
      expect(nextIntentId, isNot(restoreIntentId));
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-RECEIVER',
          name: 'Live before second restore',
          price: 47,
          cost: 29,
          stock: 0,
          category: 'R18 controlled receive witness',
        ),
      );
      final prewarmedEndpoint = DirectHostSyncEndpoint(host.store);
      final preRestoreSnapshot = await _readHostSnapshot(
        host,
        prewarmedEndpoint,
        'r18-prewarmed-client',
      );
      expect(
        ((preRestoreSnapshot.payload['products'] as List<dynamic>).single
            as Map)['name'],
        'Live before second restore',
      );
      await _authorizeMerge(host);
      await host.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: selectedProducts,
        restoreIntentId: nextIntentId,
      );
      final secondGeneration = await _localScalar(
        host,
        'host_snapshot_generation_v1',
      );
      expect(secondGeneration, isNot(firstGeneration));
      expect(await _restoreEventCount(host), firstEventCount + 1);
      await _authorizeMerge(host);
      Object? supersededIntent;
      try {
        await host.store.recovery.importBackupJson(
          backup,
          selectedSectionIds: selectedProducts,
          restoreIntentId: restoreIntentId,
        );
      } catch (error) {
        supersededIntent = error;
      }
      expect(supersededIntent, isNotNull);
      expect(
        supersededIntent.toString(),
        contains('Restore intent was superseded by a newer restore.'),
      );
      expect(await _restoreEventCount(host), firstEventCount + 1);
      expect(
        await _localScalar(host, 'host_snapshot_generation_v1'),
        secondGeneration,
      );

      final prewarmedAfterRestore = await _readHostSnapshot(
        host,
        prewarmedEndpoint,
        'r18-prewarmed-client',
      );
      expect(
        prewarmedAfterRestore.manifest['jobId'],
        isNot(preRestoreSnapshot.manifest['jobId']),
      );
      expect(
        ((prewarmedAfterRestore.payload['products'] as List<dynamic>).single
            as Map)['name'],
        'Archived restore value',
      );
      await expectLater(
        prewarmedEndpoint.handleRequest(
          'direct_client_snapshot_chunk',
          <String, dynamic>{
            'deviceId': 'r18-prewarmed-client',
            'index': 0,
            'jobId': preRestoreSnapshot.manifest['jobId'],
          },
        ),
        throwsA(isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('generation changed'),
        )),
      );
      final legacyChunkResponse = await prewarmedEndpoint.handleRequest(
        'direct_client_snapshot_chunk',
        const <String, dynamic>{
          'deviceId': 'r18-legacy-client',
          'index': 0,
        },
      );
      expect(legacyChunkResponse['chunk'], isA<Map>());
      final freshEndpoint = prewarmedEndpoint;
      final freshSnapshot = await _readHostSnapshot(
        host,
        freshEndpoint,
        'r18-controlled-client',
      );
      expect(
        freshSnapshot.manifest['jobId'],
        isNot(preRestoreSnapshot.manifest['jobId']),
      );
      expect(
        freshSnapshot.payload['snapshotGeneration'],
        secondGeneration,
      );
      expect(
        ((freshSnapshot.payload['products'] as List<dynamic>).single as Map)
            ['name'],
        'Archived restore value',
      );
      final servedSnapshotJson = jsonEncode(freshSnapshot.payload);
      final servedSequence = host.store.sync
          .snapshotGeneratedSequenceFromJson(servedSnapshotJson);
      final servedCursor = host.store.sync
          .snapshotGeneratedAtFromJson(servedSnapshotJson);
      expect(servedSequence, greaterThan(0));
      expect(freshSnapshot.payload['syncGeneratedAt'], isNotEmpty);
      final manifest = freshSnapshot.manifest;
      final chunks = <Map<String, dynamic>>[];
      final chunkCount = (manifest['totalChunks'] as num).toInt();
      for (var index = 0; index < chunkCount; index++) {
        final response = await freshEndpoint.handleRequest(
          'direct_client_snapshot_chunk',
          <String, dynamic>{
            'deviceId': 'r18-controlled-client',
            'index': index,
            'jobId': manifest['jobId'],
          },
        );
        chunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
      }
      expect(
        host.store.catalog.productById(productId)?.name,
        'Archived restore value',
      );
      final hostStoreId = host.store.runtime.identity.storeId;
      final hostBranchId = host.store.runtime.identity.branchId;
      await host.close();

      final clientFile = File('${root.path}/client.sqlite');
      final clientSecureValues = <String, String>{};
      final client = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        pairedHostDeviceId: hostDeviceId,
        file: clientFile,
        secureStorageValues: clientSecureValues,
      );
      await client.store.runtime.updateIdentityDuringSetup(
        client.store.runtime.identity.copyWith(
          hostDeviceId: hostDeviceId,
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      await DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: hostDeviceId,
        setupComplete: true,
      ).save();
      final clientDeviceId = client.store.runtime.identity.deviceId;
      var durableBeforeAck = false;
      final controlledPeer = _R18ControlledRestorePeer(
        manifest: Map<String, dynamic>.from(manifest),
        chunks: chunks,
        onAcknowledgement: () async {
          final products = await BusinessSqliteStore.readProducts(
            client.database,
          );
          expect(
            products.singleWhere((product) => product.id == productId).name,
            'Archived restore value',
          );
          durableBeforeAck = true;
        },
      );
      final requestSession = DirectPeerRequestSession(controlledPeer);
      addTearDown(requestSession.close);
      final result = await DirectClientSyncService(
        client.store,
        requestSession,
      ).rebuildFromHostSnapshot();

      expect(result.ok, isTrue);
      expect(client.store.runtime.identity.storeId, hostStoreId);
      expect(client.store.runtime.identity.branchId, hostBranchId);
      expect(client.store.runtime.identity.deviceId, clientDeviceId);
      expect(client.store.runtime.identity.isClient, isTrue);
      expect(
        controlledPeer.requests.map((request) => request['requestKind']),
        <String>[
          'direct_client_snapshot_manifest',
          ...List<String>.filled(
            chunkCount,
            'direct_client_snapshot_chunk',
          ),
          'direct_client_ack',
        ],
      );
      expect(
        controlledPeer.requests.map((request) => request['requestId']).toSet(),
        hasLength(chunkCount + 2),
      );
      expect(
        controlledPeer.requests.every(
          (request) => request['deviceId'] == client.store.sync.deviceId,
        ),
        isTrue,
      );
      expect(controlledPeer.acknowledgements, hasLength(1));
      expect(durableBeforeAck, isTrue);
      final acknowledgement = controlledPeer.acknowledgements.single;
      expect(acknowledgement['deviceId'], client.store.sync.deviceId);
      expect(acknowledgement['ackSequence'], servedSequence);
      expect(acknowledgement['appliedSequence'], servedSequence);
      expect(acknowledgement['ackCursor'], servedCursor.toIso8601String());
      expect(acknowledgement['appliedCursor'], servedCursor.toIso8601String());
      expect(
        client.store.catalog.productById(productId)?.name,
        'Archived restore value',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        client.database,
      );
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Archived restore value',
      );
      expect(
        durableProducts.where((product) => product.id == productId),
        hasLength(1),
      );
      expect(
        (await BusinessSqliteStore.readCustomers(client.database))
            .singleWhere((customer) => customer.id == unselectedCustomerId)
            .name,
        'Live unselected customer',
      );

      await client.close();
      final reopenedClient = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        pairedHostDeviceId: hostDeviceId,
        file: clientFile,
        secureStorageValues: clientSecureValues,
        preserveExistingIdentity: true,
      );
      expect(
        reopenedClient.store.catalog.productById(productId)?.name,
        'Archived restore value',
      );
      final reopenedClientProducts = await BusinessSqliteStore.readProducts(
        reopenedClient.database,
      );
      expect(
        reopenedClientProducts
            .singleWhere((product) => product.id == productId)
            .name,
        'Archived restore value',
      );
      expect(
        (await BusinessSqliteStore.readCustomers(reopenedClient.database))
            .singleWhere((customer) => customer.id == unselectedCustomerId)
            .name,
        'Live unselected customer',
      );
    },
  );
}
