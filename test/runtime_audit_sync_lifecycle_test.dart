import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'snapshot cleanup runs only when requested and after snapshot import',
    () {
      final source = _library(
        'lib/core/sync_unified/unified_snapshot_lifecycle.dart',
      );
      final apply = _method(
        source,
        'static Future<UnifiedSnapshotApplyResult> applyEnvelope({',
      );

      expect(apply, contains('await beforeImport?.call(snapshotJson)'));
      expect(apply, contains('await store.sync.importSnapshotJson(snapshotJson)'));
      expect(apply, contains('if (markAllSyncChangesSynced)'));
      expect(apply, contains('store.sync.markAllChangesSynced()'));
      expect(apply, contains('if (cleanupSoftDeleted)'));
      expect(apply, contains('store.sync.cleanupSoftDeletedRecords()'));
      expect(apply, contains('if (verifyLocalData)'));
      expect(
        apply.indexOf('store.sync.importSnapshotJson(snapshotJson)'),
        lessThan(apply.indexOf('if (cleanupSoftDeleted)')),
      );
      expect(
        apply.indexOf('if (cleanupSoftDeleted)'),
        lessThan(apply.indexOf('if (verifyLocalData)')),
      );
    },
  );

  test(
    'Direct Host peer acknowledgement settles local work only for a known device',
    () {
      final source = _library(
        'lib/core/services/direct_sync_protocol_service.dart',
      );
      final ack = _method(source, 'Future<Map<String, dynamic>> _handleAck(');

      expect(ack, contains("payload['deviceId']?.toString().trim()"));
      expect(ack, contains("payload['appliedSequence']"));
      expect(ack, contains("payload['ackSequence']"));
      expect(ack, contains('if (deviceId.isNotEmpty)'));
      expect(ack, contains('SyncDeviceStateStore.recordPeerSyncResult('));
      expect(ack, contains("transport: 'direct'"));
      expect(ack, contains('store.sync.settleHostQueueThroughPeerAck()'));
      expect(ack, contains('store.sync.compactSyncedHistoryForMaintenance()'));
      expect(ack, contains("'appliedSequence': appliedSequence"));
      expect(ack, contains("'ackSequence': ackSequence"));
      expect(
        ack.indexOf('SyncDeviceStateStore.recordPeerSyncResult('),
        lessThan(ack.indexOf('store.sync.settleHostQueueThroughPeerAck()')),
      );
    },
  );

  test(
    'Direct Host listener restart backs off and stops after role or close changes',
    () {
      final source = _library(
        'lib/core/sync_unified/direct_sync_transport_adapter.dart',
      );
      final open = _method(source, 'Future<void> _openHostManager()');
      final schedule = _method(source, 'void _scheduleHostRestart()');
      final restart = _method(
        source,
        'Future<void> _restartHostManager(DirectPeerHostManager manager)',
      );

      expect(open, contains('await manager.start()'));
      expect(open, contains('_lastHostListenerError = error'));
      expect(open, contains('_scheduleHostRestart()'));
      expect(schedule, contains('_hostStopRequested'));
      expect(schedule, contains('!store.runtime.identity.isHost'));
      expect(schedule, contains('Duration(seconds: 2)'));
      expect(schedule, contains('_startHostListener()'));
      expect(restart, contains('await manager.close()'));
      expect(restart, contains('Duration(seconds: 1)'));
      expect(restart, contains('identical(_hostManager, manager)'));
      expect(
        restart,
        contains('if (!_hostStopRequested && store.runtime.identity.isHost)'),
      );
    },
  );

  test(
    'failed first Direct snapshot restores the provisional pairing state',
    () {
      final source = _library(
        'lib/features/settings/sync_setup_page_pairing.dart',
      );
      final connect = _method(source, 'Future<void> _connectDirect()');

      expect(
        connect,
        contains('final previousIdentity = widget.store.runtime.identity'),
      );
      expect(
        connect,
        contains('final previousDirectSettings = DirectSyncSettings.load()'),
      );
      expect(connect, contains('var provisionalPairingCreated = false'));
      expect(connect, contains('if (!provisionalPairingCreated) return'));
      expect(connect, contains('peerDeviceId:'));
      expect(connect, contains('setupComplete: false'));
      expect(connect, contains('updateIdentityDuringSetup(previousIdentity)'));
      expect(connect, contains('claimPairingCode(code'));
      expect(connect, contains('provisionalPairingCreated = true'));
      expect(connect, contains('rebuildFromHostSnapshot('));
      expect(connect, contains('if (!snapshot.ok)'));
      expect(connect, contains('await rollbackProvisionalPairing()'));
      expect(connect, contains('provisionalPairingCreated = false'));
      expect(connect, contains('_finishSuccessfulConnection('));
    },
  );

  test(
    'legacy Direct link repair is limited to trusted active client devices',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_monitoring.dart',
      );
      final load = _method(
        source,
        'Future<_DirectMonitoringSnapshot> _loadAndAdoptDirectDevices(',
      );
      final repair = _method(
        source,
        'Future<bool> _repairLegacyDirectDeviceLinks(',
      );

      expect(load, contains('service.listDevicesWithLimit(directSettings)'));
      expect(load, contains('_repairLegacyDirectDeviceLinks('));
      expect(load, contains('if (repaired)'));
      expect(load, contains('await _adoptDirectRegistryDevices(devices)'));
      expect(repair, contains('if (!identity.isHost) return false'));
      expect(repair, contains('if (hostDeviceId.isEmpty) return false'));
      expect(repair, contains('settings.hostRegistry.keys'));
      expect(repair, contains('settings.pairedDevices.keys'));
      expect(repair, contains('..remove(hostDeviceId)'));
      expect(repair, contains('trustedDeviceIds.contains(deviceId)'));
      expect(repair, contains('device.revoked'));
      expect(repair, contains("device.role.trim().toLowerCase() == 'host'"));
      expect(repair, contains('device.hostDeviceId.trim().isEmpty'));
      expect(repair, contains('service.repairLegacyDirectDeviceLinks('));
    },
  );

  test(
    'Direct device registry adopts linked peers and refreshes trusted names',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_monitoring.dart',
      );
      final adopt = _method(
        source,
        'Future<void> _adoptDirectRegistryDevices(',
      );

      expect(adopt, contains('if (!identity.isHost) return'));
      expect(adopt, contains('if (hostDeviceId.isEmpty) return'));
      expect(adopt, contains('device.revoked'));
      expect(adopt, contains("device.role.trim().toLowerCase() == 'host'"));
      expect(adopt, contains('settings.hostRegistry[clientDeviceId]'));
      expect(adopt, contains('deviceName: directDeviceName.isNotEmpty'));
      expect(adopt, contains('lastSeenAt: device.lastSeenAt ?? before.lastSeenAt'));
      expect(adopt, contains('device.hostDeviceId.trim() != hostDeviceId'));
      expect(adopt, contains('withDirectPairedHostRegistryDevice('));
      expect(adopt, contains('deviceToken: \'\''));
      expect(adopt, contains('if (changed) await settings.save()'));
    },
  );

  test(
    'pairing countdown expires codes and throttles Direct status checks',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_pairing_actions.dart',
      );
      final timer = _method(source, 'void _startPairingCountdownTimer()');
      final refresh = _method(
        source,
        'Future<void> _refreshDirectPairingStatus()',
      );

      expect(timer, contains('Timer.periodic(const Duration(seconds: 1)'));
      expect(timer, contains('_expireLanPairingCode()'));
      expect(timer, contains('_expireDirectPairingCode()'));
      expect(timer, contains('_refreshLanPairingConsumedState()'));
      expect(timer, contains('now.difference(lastCheck).inSeconds >= 5'));
      expect(timer, contains('_refreshDirectPairingStatus()'));
      expect(
        refresh,
        contains('code.isEmpty ||'),
      );
      expect(refresh, contains('_directPairingStatusInFlight'));
      expect(refresh, contains('generation != _directPairingStatusGeneration'));
      expect(refresh, contains('if (!settings.isConfigured) return'));
      expect(refresh, contains('pairingCodeStatus(settings, code)'));
      expect(refresh, contains("result.status == 'consumed'"));
      expect(refresh, contains("_adoptConsumedDirectPairingDevice(result)"));
      expect(
        refresh,
        contains("result.status == 'expired' || result.status == 'invalid'"),
      );
    },
  );

  test(
    'Direct entitlement refresh trusts positive server results and fails closed',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_configuration.dart',
      );
      final refresh = _method(
        source,
        'Future<void> _refreshDirectSyncPlanAccess()',
      );

      expect(refresh, contains('_refreshDirectEntitlementSession('));
      expect(refresh, contains('refreshToken,'));
      expect(refresh, contains('AccountAuthService.cacheOnlineResult(result'));
      expect(refresh, contains('planAllowed = result.directSyncEnabled'));
      expect(refresh, contains('cacheGeneration == _directEntitlementCacheGeneration'));
      expect(refresh, isNot(contains('checkDirectSyncPlanAccess(')));
      expect(refresh, contains('if (planAllowed != null) _directSyncPlanAllowed = planAllowed'));
      expect(refresh, contains('catch (error)'));
      expect(
        refresh,
        contains('generation == _directSyncPlanRefreshGeneration'),
      );
      expect(
        refresh,
        contains("_status = 'Could not verify Direct Sync access. Recheck when online.'"),
      );
    },
  );
}
