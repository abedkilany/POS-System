import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _recoveryIntentKey = 'direct_recovery_claim_intent_v1';

Future<Map<String, dynamic>> _pendingIntent() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key LIKE '${_recoveryIntentKey}_%'",
  ).get();
  return jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SYS-005 recovery retry reuses the durable intent after an ambiguous claim response',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        't01c-peer-recovery-intent-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final database = File('${directory.path}/recovery.sqlite');
      final secureValues = <String, String>{};
      var fixture = await M03Fixture.open(
        file: database,
        secureStorageValues: secureValues,
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{'accountToken': 'isolated-account-token'}),
      );

      final claimBodies = <Map<String, dynamic>>[];
      final firstClient = MockClient((request) async {
        expect(request.url.path, '/api/sync/recovery/claim');
        claimBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        throw const SocketException('controlled lost claim response');
      });
      final settings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://recovery.example.invalid',
      );
      final first = await DirectControlPlaneService(
        fixture.store,
        client: firstClient,
      ).recoverExistingStoreFromDirect(
        settings,
        storeId: 'ST-M03AUDIT',
        branchId: 'BR-M03AUDIT',
      );
      expect(first.ok, isFalse);
      expect(claimBodies, hasLength(1));
      final firstIntent = claimBodies.single['requestId'];
      expect(firstIntent, isA<String>());
      expect(firstIntent, isNotEmpty);
      expect((await _pendingIntent())['requestId'], firstIntent);

      await firstClient.close();
      await fixture.close();
      fixture = await M03Fixture.open(
        file: database,
        secureStorageValues: secureValues,
      );
      expect((await _pendingIntent())['requestId'], firstIntent);

      final secondClient = MockClient((request) async {
        expect(request.url.path, '/api/sync/recovery/claim');
        claimBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': false,
            'error': 'controlled unavailable response',
          }),
          503,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      final second = await DirectControlPlaneService(
        fixture.store,
        client: secondClient,
      ).recoverExistingStoreFromDirect(
        settings,
        storeId: 'ST-M03AUDIT',
        branchId: 'BR-M03AUDIT',
      );
      expect(second.ok, isFalse);
      expect(claimBodies, hasLength(2));
      expect(claimBodies[1]['requestId'], firstIntent);
      expect(claimBodies[1], claimBodies[0]);
      expect((await _pendingIntent())['stage'], 'claim_pending');
      expect((await _pendingIntent())['requestId'], firstIntent);
      await secondClient.close();
    },
  );
}
