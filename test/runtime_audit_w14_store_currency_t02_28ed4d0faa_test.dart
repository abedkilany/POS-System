// T02 targeted integration: 9901b2f33e0a6c1a61d62515c61f792cfedae8fe
// Original witness: test/runtime_audit_w14_store_currency_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);




























  test(
    'AUD-T01C-W14-SET-001-PW-01 setup identity persists typed and compatibility rows plus device sync state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final updated = store.runtime.identity.copyWith(
        deviceName: 'W14 physical identity witness',
      );
      final deviceStateBefore =
          SyncDeviceStateStore.load(store.runtime.identity).toJson();
      await store.runtime.updateIdentityDuringSetup(updated);

      final db = SqliteMigrationManager.database!;
      final identitySettings = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      final identityMirror = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      final persistedIdentity =
          jsonDecode(identitySettings.read<String>('value'))
              as Map<String, dynamic>;
      final mirroredIdentity =
          jsonDecode(identityMirror.read<String>('value'))
              as Map<String, dynamic>;
      expect(persistedIdentity, updated.toJson());
      expect(persistedIdentity['deviceName'], updated.deviceName);
      expect(mirroredIdentity, persistedIdentity);

      final deviceStateSettings = await db.customSelect(
        "SELECT value FROM settings "
        "WHERE key = 'host_authoritative_sync_device_state_v1'",
      ).getSingle();
      final deviceStateMirror = await db.customSelect(
        "SELECT value FROM local_key_values "
        "WHERE key = 'host_authoritative_sync_device_state_v1'",
      ).getSingle();
      final persistedDeviceState =
          jsonDecode(deviceStateSettings.read<String>('value'))
              as Map<String, dynamic>;
      expect(
        jsonDecode(deviceStateMirror.read<String>('value')),
        persistedDeviceState,
      );
      expect(persistedDeviceState['deviceId'], updated.deviceId);
      expect(persistedDeviceState['storeId'], updated.storeId);
      expect(persistedDeviceState['branchId'], updated.branchId);
      expect(persistedDeviceState['hostDeviceId'], updated.hostDeviceId);
      expect(
        persistedDeviceState['activeTransport'],
        updated.activeSyncTransportNormalized,
      );
      for (final cursorKey in <String>[
        'lastAppliedHostCursor',
        'lastAckCursor',
        'lastAppliedSequence',
        'lastAckSequence',
        'directLastAppliedHostCursor',
        'directLastAckCursor',
        'directLastAppliedSequence',
        'directLastAckSequence',
        'lanLastAppliedHostCursor',
        'lanLastAckCursor',
        'lanLastAppliedSequence',
        'lanLastAckSequence',
      ]) {
        expect(persistedDeviceState[cursorKey], deviceStateBefore[cursorKey]);
      }
    },
  );








}
