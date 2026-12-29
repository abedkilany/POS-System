import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blank Direct pairing code is rejected before control-plane request',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(fixture.close);
    final identityBefore = fixture.store.runtime.identity.toJson();
    final persistedIdentityBefore =
        LocalDatabaseService.getString('app_identity_v1');
    final directBefore = DirectSyncSettings.load().toJson();
    var requests = 0;
    final pairingService = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requests++;
        throw StateError('Unexpected Direct pairing request.');
      }),
    );
    addTearDown(pairingService.dispose);
    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:43210',
        setupComplete: false,
      ),
      pairingService: pairingService,
    );

    final result = await adapter.claimPairingCode('  \t  ');

    expect(result.ok, isFalse);
    expect(result.message, 'Direct pairing code is required.');
    expect(requests, 0);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(
      LocalDatabaseService.getString('app_identity_v1'),
      persistedIdentityBefore,
    );
    expect(DirectSyncSettings.load().toJson(), directBefore);
  });
}
