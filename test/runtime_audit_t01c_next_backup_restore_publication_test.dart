import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R18 SYS-003.retry_idempotency: same selected-customer merge keeps one durable update on replay',
    () async {
      final fixture = await M03Fixture.open();
      const customerId = 'r17-a05-sys003-merge-retry-customer';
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
}
