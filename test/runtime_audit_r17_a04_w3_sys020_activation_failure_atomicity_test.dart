import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _durableTransferState(M03Fixture fixture) async {
  await LocalDatabaseService.flushPendingWrites();
  final result = <String, Object?>{};
  for (final key in <String>[
    'app_identity_v1',
    'host_transfer_approved_device_v1',
  ]) {
    final settingsRow = await fixture.database
        .customSelect(
      'SELECT value FROM settings WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
        )
        .getSingleOrNull();
    final mirrorRow = await fixture.database
        .customSelect(
      'SELECT value FROM local_key_values WHERE key = ?',
      variables: <Variable<Object>>[Variable<String>(key)],
        )
        .getSingleOrNull();
    result['settings:$key'] = settingsRow?.read<String>('value');
    result['mirror:$key'] = mirrorRow?.read<String>('value');
  }
  for (final table in <String>[
    'sync_events',
    'pending_sync_changes',
    'sync_queue',
  ]) {
    final rows = await fixture.database
        .customSelect('SELECT * FROM $table ORDER BY id')
        .get();
    result[table] = rows.map((row) => row.data).toList();
  }
  return result;
}

Map<String, dynamic> _stableIdentity(AppIdentity identity) =>
    Map<String, dynamic>.of(identity.toJson())..remove('updatedAt');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-A04-SYS-020 identity fault preserves Client preimage and reopen retry commits',
    () async {
      final databaseFile = File(
        '${Directory.systemTemp.path}/sys020-activation-${DateTime.now().microsecondsSinceEpoch}.sqlite',
      );
      var fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      addTearDown(() async {
        await fixture.close();
        if (databaseFile.existsSync()) await databaseFile.delete();
      });
      final identityBefore = fixture.store.runtime.identity;
      final deviceId = identityBefore.deviceId;
      await LocalDatabaseService.setString(
        'host_transfer_approved_device_v1',
        deviceId,
      );
      final settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://r17-sys020-transfer.invalid',
      );
      final requests = <http.Request>[];
      final controlPlane = DirectControlPlaneService(
        fixture.store,
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'POST' &&
              request.url.path == '/api/sync/host-transfer/activate') {
            return http.Response('{"ok":true}', 200);
          }
          return http.Response('unexpected request', 404);
        }),
      );
      final remote = await controlPlane.activateHostTransfer(settings);
      expect(remote.ok, isTrue);
      expect(requests, hasLength(1));
      expect(jsonDecode(requests.single.body), <String, Object?>{
        'storeId': identityBefore.storeId,
        'branchId': identityBefore.branchId,
        'newHostDeviceId': deviceId,
      });
      final durableBefore = await _durableTransferState(fixture);

      await fixture.database.customStatement('''
        CREATE TRIGGER r17_sys020_abort_identity
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'app_identity_v1'
        BEGIN SELECT RAISE(ABORT, 'R17 SYS-020 identity persistence fault'); END
      ''');
      try {
        await expectLater(
          fixture.store.sync.activateApprovedHostTransfer(),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains(
                'R17 SYS-020 identity persistence fault',
              ),
            ),
          ),
        );

        // A local transaction failure leaves the runtime and durable identity
        // at the Client preimage and rolls back the receipt and outbox together.
        expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
        expect(
          LocalDatabaseService.getString('host_transfer_approved_device_v1'),
          deviceId,
        );
        expect(await _durableTransferState(fixture), durableBefore);

        final durableIdentityRow = await fixture.database
            .customSelect(
              "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
            )
            .getSingle();
        final durableIdentity = AppIdentity.fromJson(
          jsonDecode(durableIdentityRow.read<String>('value'))
              as Map<String, dynamic>,
        );
        expect(durableIdentity.deviceRole, DeviceRole.client);
        expect(durableIdentity.hostDeviceId, identityBefore.hostDeviceId);
        expect(
          _stableIdentity(durableIdentity),
          _stableIdentity(identityBefore),
        );

        final settingsActions = File(
          'lib/features/settings/settings_page_sync_pairing_actions.dart',
        ).readAsStringSync();
        final activationAction = settingsActions.substring(
          settingsActions.indexOf(
            'Future<void> _activateApprovedHostTransferFromUi()',
          ),
          settingsActions.indexOf('String _normalizedPairingId('),
        );
        final remoteActivation = activationAction.indexOf(
          'await _controlPlaneService().activateHostTransfer(direct)',
        );
        final localActivation = activationAction.indexOf(
          'await widget.store.sync.activateApprovedHostTransfer()',
        );
        expect(remoteActivation, greaterThanOrEqualTo(0));
        expect(localActivation, greaterThan(remoteActivation));
        expect(
          activationAction,
          contains('if (direct.apiBaseUrl.trim().isNotEmpty)'),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS r17_sys020_abort_identity',
        );
        controlPlane.dispose();
      }

      await fixture.close();
      fixture = await M03Fixture.open(
        file: databaseFile,
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
      );
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        deviceId,
      );
      final reopenedBeforeRetry = await _durableTransferState(fixture);
      expect(reopenedBeforeRetry, durableBefore);

      // The remote Direct activation was already acknowledged. Retry the
      // local durable activation once after the receiver has reopened.
      await fixture.store.sync.activateApprovedHostTransfer();
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
      expect(fixture.store.runtime.identity.hostDeviceId, deviceId);
      expect(
        LocalDatabaseService.getString('host_transfer_approved_device_v1'),
        deviceId,
      );
      final retriedState = await _durableTransferState(fixture);
      final activatedIdentityRow = await fixture.database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      final activatedIdentity = AppIdentity.fromJson(
        jsonDecode(activatedIdentityRow.read<String>('value'))
            as Map<String, dynamic>,
      );
      expect(activatedIdentity.deviceRole, DeviceRole.host);
      expect(activatedIdentity.hostDeviceId, deviceId);
      expect(
        (retriedState['sync_events']! as List<Object?>).length,
        (durableBefore['sync_events']! as List<Object?>).length + 1,
      );
      expect(
        (retriedState['sync_queue']! as List<Object?>).length,
        (durableBefore['sync_queue']! as List<Object?>).length + 1,
      );
    },
  );
}
