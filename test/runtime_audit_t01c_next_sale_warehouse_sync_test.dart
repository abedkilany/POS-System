import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/branch_sale_warehouse.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _CapturedBranchPeer implements SecurePeerSession {
  _CapturedBranchPeer(this.pull, this.onAck);

  final Map<String, dynamic> pull;
  final Future<void> Function(Map<String, dynamic>) onAck;
  final _responses = StreamController<Map<String, dynamic>>.broadcast();

  @override
  String get transportType => 'controlled-branch-direct';

  @override
  Stream<Map<String, dynamic>> get messages => _responses.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    expect(type, 'direct_request');
    final kind = payload['requestKind'];
    expect(kind, anyOf('direct_client_pull', 'direct_client_ack'));
    if (kind == 'direct_client_ack') await onAck(payload);
    _responses.add({
      'type': 'direct_response',
      'requestId': payload['requestId'],
      'ok': true,
      if (kind == 'direct_client_pull') ...pull,
    });
  }

  @override
  Future<void> close() => _responses.close();
}

Future<String?> _readKey(M03Fixture fixture, String key) async {
  final row = await fixture.database.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <drift.Variable<Object>>[drift.Variable<String>(key)],
  ).getSingleOrNull();
  return row?.read<String>('value');
}

void main() {
  testWidgets(
    'INV-002 Settings sale warehouse reaches only an authenticated same-branch Direct Client before ACK',
    (tester) async {
      m03UseWideView(tester);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-sale-warehouse-'),
      ))!;
      addTearDown(() => root.delete(recursive: true));
      final hostFile = File('${root.path}/host.sqlite');
      final clientFile = File('${root.path}/client.sqlite');
      final hostSecrets = <String, String>{};
      final clientSecrets = <String, String>{};
      const otherBranch = 'BR-OTHER';
      const warehouseName = 'R18 Central sales warehouse';
      final clientIdentity = (await tester.runAsync(() async {
        final fixture = await M03Fixture.open(file: clientFile, role: DeviceRole.client,
            secureStorageValues: clientSecrets);
        final identity = fixture.store.runtime.identity;
        await fixture.close();
        return identity;
      }))!;
      final host = (await tester.runAsync(() => M03Fixture.open(
        file: hostFile,
        syncMode: SyncMode.directConnected,
        secureStorageValues: hostSecrets,
      )))!;
      final cursor = DateTime.now().toUtc();
      final warehouse = (await tester.runAsync(() => host.store.inventory
          .createWarehouse(name: warehouseName, code: 'R18INV002')))!;
      final hostIdentity = host.store.runtime.identity;
      final activeKey = BranchSaleWarehouse.valueKey(hostIdentity);
      final unrelatedKey =
          BranchSaleWarehouse.valueKey(hostIdentity.copyWith(branchId: otherBranch));
      await tester.runAsync(() => LocalDatabaseService.setString(
        unrelatedKey, 'unchanged-host-branch-warehouse',
      ));
      await tester.pumpWidget(m03App(Scaffold(body: SettingsPage(
        store: host.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      ))));
      await tester.pump();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final branchNav = find.text(tr.text('settings_branches_warehouses')).first;
      await tester.ensureVisible(branchNav);
      await tester.tap(branchNav);
      await tester.pumpAndSettle();
      final dropdown = find.byKey(const ValueKey('branch-sale-warehouse'));
      await tester.scrollUntilVisible(dropdown, 250, scrollable: find.byType(Scrollable).last);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          if (find.text(warehouseName).evaluate().isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        await tester.tap(find.text(warehouseName).last);
        for (var attempt = 0; attempt < 100; attempt++) {
          if (await _readKey(host, activeKey) == warehouse.id) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('Settings selection did not reach SQLite.');
      });
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => _readKey(host, activeKey)), warehouse.id);
      expect(await tester.runAsync(() => _readKey(host, unrelatedKey)),
          'unchanged-host-branch-warehouse');

      final request = {
        'deviceId': clientIdentity.deviceId,
        'storeEpoch': hostIdentity.storeEpoch,
        'since': cursor.toIso8601String(),
      };
      final sameScope = (
        storeId: hostIdentity.storeId,
        branchId: hostIdentity.branchId,
        storeEpoch: hostIdentity.storeEpoch,
      );
      final captured = (await tester.runAsync(() async {
        final eligible = DirectHostSyncEndpoint(host.store,
            authenticatedDeviceId: clientIdentity.deviceId, authorization: sameScope);
        final foreign = DirectHostSyncEndpoint(host.store,
            authenticatedDeviceId: clientIdentity.deviceId, authorization: (
              storeId: sameScope.storeId,
              branchId: otherBranch,
              storeEpoch: sameScope.storeEpoch,
            ));
        final unbound = DirectHostSyncEndpoint(host.store);
        final first = await eligible.handleRequest('direct_client_pull', request);
        final replay = await eligible.handleRequest('direct_client_pull', request);
        expect(first['branchSaleWarehouse'], replay['branchSaleWarehouse']);
        expect((await foreign.handleRequest('direct_client_pull', request))
            .containsKey('branchSaleWarehouse'), isFalse);
        expect((await unbound.handleRequest('direct_client_pull', request))
            .containsKey('branchSaleWarehouse'), isFalse);
        final impersonated = await eligible.handleRequest(
          'direct_client_pull', {...request, 'deviceId': 'unknown-device'},
        );
        expect(impersonated.containsKey('branchSaleWarehouse'), isFalse);
        final staleEpoch = await eligible.handleRequest(
          'direct_client_pull', {...request, 'storeEpoch': hostIdentity.storeEpoch + 1},
        );
        expect(staleEpoch.containsKey('branchSaleWarehouse'), isFalse);
        return first;
      }))!;
      final event = Map<String, dynamic>.from(captured['branchSaleWarehouse'] as Map);
      expect(event['warehouseId'], warehouse.id);
      final eventScope = base64Url.encode(utf8.encode(jsonEncode([
        hostIdentity.storeId, hostIdentity.branchId, hostIdentity.storeEpoch,
      ])));
      final eventKey = 'sale_warehouse_event_v1_$eventScope';
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(host.close);

      final ack = (await tester.runAsync(() async {
        final client = await M03Fixture.open(file: clientFile, role: DeviceRole.client,
            pairedHostDeviceId: hostIdentity.deviceId, secureStorageValues: clientSecrets);
        expect(client.store.runtime.identity.deviceId, clientIdentity.deviceId);
        await LocalDatabaseService.setString(unrelatedKey, 'unchanged-client-branch-warehouse');
        await LocalDatabaseService.setString('settings_client_preference', 'unchanged-client-preference');
        await SyncDeviceStateStore.recordSyncResult(client.store.runtime.identity,
            transport: 'direct', appliedCursor: cursor);
        final acknowledgements = <Map<String, dynamic>>[];
        final wire = _CapturedBranchPeer(captured, (packet) async {
          expect(await _readKey(client, activeKey), warehouse.id);
          expect(client.store.inventory.resolveWarehouseForSale(
            warehouseId: client.store.inventory.saleWarehouseId,
          ).id, warehouse.id);
          expect(jsonDecode((await _readKey(client, eventKey))!)['eventId'], event['eventId']);
          expect(packet['saleWarehouseEventId'], event['eventId']);
          acknowledgements.add(Map<String, dynamic>.from(packet));
        });
        final session = DirectPeerRequestSession(wire);
        final service = DirectClientSyncService(client.store, session);
        try {
          expect((await service.pullChanges()).ok, isTrue);
          expect((await service.pullChanges()).ok, isTrue);
        } finally {
          await session.close();
          await client.close();
        }
        expect(acknowledgements, hasLength(2));
        return acknowledgements.last;
      }))!;
      await tester.runAsync(() async {
        final reopened = await M03Fixture.open(file: clientFile, role: DeviceRole.client,
            preserveExistingIdentity: true, secureStorageValues: clientSecrets);
        expect(await _readKey(reopened, activeKey), warehouse.id);
        expect(await _readKey(reopened, unrelatedKey), 'unchanged-client-branch-warehouse');
        expect(await _readKey(reopened, 'settings_client_preference'), 'unchanged-client-preference');
        await reopened.close();
        final receivingHost = await M03Fixture.open(file: hostFile,
            preserveExistingIdentity: true, secureStorageValues: hostSecrets);
        final endpoint = DirectHostSyncEndpoint(receivingHost.store,
            authenticatedDeviceId: clientIdentity.deviceId, authorization: sameScope);
        final response = await endpoint.handleRequest('direct_client_ack', ack);
        expect(response['saleWarehouseEventId'], event['eventId']);
        final peerKey = base64Url.encode(utf8.encode(clientIdentity.deviceId));
        expect(await _readKey(receivingHost, 'sale_warehouse_ack_v1_${eventScope}_$peerKey'),
            event['eventId']);
      });
    },
  );
}
