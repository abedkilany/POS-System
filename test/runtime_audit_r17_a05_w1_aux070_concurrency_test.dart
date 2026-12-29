import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-070.concurrency: overlapping post-restore Direct Host sync calls are shared',
    () async {
      final fixture = await M03Fixture.open();
      final storeId = fixture.store.runtime.identity.storeId;
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      final directSettings = const DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: 'r17-a05-aux070-peer',
        setupComplete: true,
      );
      await directSettings.save();
      final persistedSettings = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'direct_sync_settings_v1'",
      ).getSingle();
      final settingsBefore = persistedSettings.read<String>('value');

      SyncDiagnosticsLog.clearSyncTrace();
      final gate = Completer<UnifiedSyncResult>();
      var activeHostStarts = 0;
      Future<UnifiedSyncResult> controlledHostStart() {
        activeHostStarts++;
        return gate.future;
      }

      final first = SettingsBackupActions.publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: controlledHostStart,
      );
      final overlapping = SettingsBackupActions
          .publishImportedSnapshotToActiveTransport(
        fixture.store,
        runActiveSync: controlledHostStart,
      );
      expect(activeHostStarts, 1);
      gate.complete(const UnifiedSyncResult(
        ok: true,
        message: 'Controlled active Direct Host path ready.',
      ));
      await Future.wait(<Future<void>>[first, overlapping]);

      expect(activeHostStarts, 1);
      expect(
        SyncDiagnosticsLog.syncTraceLines
            .where((line) => line.contains('backupImport:activeDirectHostSyncInvoked')),
        hasLength(1),
      );
      expect(
        SyncDiagnosticsLog.syncTraceLines
            .where((line) => line.contains('backupImport:activeDirectHostSyncReturned')),
        hasLength(1),
      );
      expect(fixture.store.runtime.identity.storeId, storeId);
      expect(fixture.store.runtime.identity.activeSyncTransportNormalized, 'direct');
      final persistedAfter = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'direct_sync_settings_v1'",
      ).getSingle();
      expect(persistedAfter.read<String>('value'), settingsBefore);
    },
  );
}
