import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';

void main() {
  test(
    'AUD-T01C-R17-A05-W2-SYS005-FA-01 failed recovery identity commit preserves runtime and durable identity',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}recovery.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2',
        deviceName: 'R17 A05 recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();

      try {
        final runtimeBefore = store.runtime.identity;
        final durableBefore = LocalDatabaseService.getString('app_identity_v1');
        var claimRequests = 0;
        var nonClaimRequests = 0;
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              claimRequests++;
              return http.Response(
                jsonEncode(<String, Object?>{
                  'ok': true,
                  'branchId': 'BR-R17-A05-NEW',
                  'deviceToken': 'r17-a05-recovered-device-token',
                  'hostDeviceId': 'DV-R17-A05-W2',
                }),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json',
                },
              );
            }
            nonClaimRequests++;
            return http.Response('{}', 500);
          }),
        );
        const trigger = 'r17_a05_sys005_abort_identity_write';
        await db.customStatement('''
          CREATE TRIGGER $trigger BEFORE INSERT ON settings
          WHEN NEW.key = 'app_identity_v1'
          BEGIN SELECT RAISE(ABORT, 'injected recovery identity write failure'); END
        ''');

        final result = await service.recoverExistingStoreFromDirect(
          const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://r17-a05-recovery.example.invalid',
          ),
          storeId: 'ST-R17-A05-NEW',
          branchId: 'BR-R17-A05-NEW',
        );

        expect(result.ok, isFalse);
        expect(result.message, contains('injected recovery identity write failure'));
        expect(claimRequests, 1);
        expect(nonClaimRequests, 0);
        expect(store.runtime.identity.toJson(), runtimeBefore.toJson());
        expect(LocalDatabaseService.getString('app_identity_v1'), durableBefore);
        final durableRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        expect(durableRows, hasLength(1));
        expect(jsonDecode(durableRows.single.read<String>('value')),
            jsonDecode(durableBefore!));
      } finally {
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );
}
