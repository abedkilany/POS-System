import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

Future<({AppStore store, Directory directory})> _storeWithRole(
    DeviceRole role) async {
  final directory = await Directory.systemTemp.createTemp('audit-w19-direct-');
  final db = VentioDriftDatabase(NativeDatabase(File(
      '${directory.path}${Platform.pathSeparator}pairing.sqlite')));
  await db.initializeFoundation();
  await LocalDatabaseService.useSqliteDatabaseForTesting(db);
  final identity = AppIdentity.defaults(
    deviceId: 'DV-W19-DIRECT',
    platform: AppPlatformType.web,
  ).copyWith(
    storeId: 'ST-W19-DIRECT',
    branchId: 'BR-W19-DIRECT',
    deviceId: role == DeviceRole.host
        ? 'DV-W19-DIRECT-HOST'
        : 'DV-W19-DIRECT-CLIENT',
    deviceName: 'W19 Direct pairing fixture',
    deviceRole: role,
    syncMode: SyncMode.directOnly,
    activeSyncTransport: 'direct',
    recoveryKey: 'W19-ISOLATED-RECOVERY-KEY',
  );
  await LocalDatabaseService.setString(
      'app_identity_v1', jsonEncode(identity.toJson()));
  await LocalDatabaseService.flushPendingWrites();
  final store = AppStore();
  await store.runtime.initialize();
  return (store: store, directory: directory);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Map<String, String> secureValues;

  setUp(() {
    secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
      final key = call.arguments['key'] as String? ?? '';
      switch (call.method) {
        case 'read':
          return secureValues[key];
        case 'write':
          secureValues[key] = call.arguments['value'] as String? ?? '';
          return null;
        case 'delete':
          secureValues.remove(key);
          return null;
        case 'containsKey':
          return secureValues.containsKey(key);
        case 'readAll':
          return secureValues;
        case 'deleteAll':
          secureValues.clear();
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
  });

  test('Direct pairing maps a fake response and sends the local Host request',
      () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    addTearDown(() async {
      fixture.store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    http.Request? captured;
    final expiresAt = DateTime.now().add(const Duration(minutes: 6));
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'code': 'A2BCD3EF4GHJ5KLM',
          'expiresAt': expiresAt.toIso8601String(),
          'storeId': 'ST-W19-DIRECT',
          'branchId': 'BR-W19-DIRECT',
          'hostDeviceId': 'DV-W19-DIRECT-HOST',
        }),
        200,
      );
    });
    final pairing = DirectPeerPairingService(fixture.store, client: client);

    final result = await pairing.createPairingCode(
      const DirectSyncSettings(
        apiBaseUrl: 'https://coordination.example.invalid/',
        peerDeviceId: '',
      ),
      ttlMinutes: 6,
    );

    expect(captured, isNotNull);
    expect(captured!.method, 'POST');
    expect(
      captured!.url,
      Uri.parse(
          'https://coordination.example.invalid/api/sync/pairing/create'),
    );
    final request = jsonDecode(captured!.body) as Map<String, dynamic>;
    expect(request['storeId'], 'ST-W19-DIRECT');
    expect(request['branchId'], 'BR-W19-DIRECT');
    expect(request['hostDeviceId'], 'DV-W19-DIRECT-HOST');
    expect(request['hostDeviceName'], 'W19 Direct pairing fixture');
    expect(request['transport'], 'direct');
    expect(request['ttlMinutes'], 6);
    expect(request['recoveryKey'], fixture.store.runtime.identity.recoveryKey);
    expect(
      request['code'],
      matches(RegExp(
          r'^[ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789]{16}$')),
    );
    expect(request['devicePublicKey'], isNotEmpty);
    expect(result.ok, isTrue);
    expect(result.code, 'A2BCD3EF4GHJ5KLM');
    expect(result.expiresAt, expiresAt);
    expect(result.storeId, 'ST-W19-DIRECT');
    expect(result.hostDeviceId, 'DV-W19-DIRECT-HOST');
  });

  test('Direct pairing denies a Client without issuing a control-plane request',
      () async {
    final fixture = await _storeWithRole(DeviceRole.client);
    addTearDown(() async {
      fixture.store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    var requestCount = 0;
    final pairing = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requestCount += 1;
        return http.Response('{}', 200);
      }),
    );

    final result = await pairing.createPairingCode(
      const DirectSyncSettings(
        apiBaseUrl: 'https://coordination.example.invalid',
        peerDeviceId: '',
      ),
    );

    expect(result.ok, isFalse);
    expect(result.code, isEmpty);
    expect(result.message, contains('not ready'));
    expect(requestCount, 0);
  });

  test('Direct pairing reports a synthetic conflict response as failure',
      () async {
    final fixture = await _storeWithRole(DeviceRole.host);
    addTearDown(() async {
      fixture.store.dispose();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await fixture.directory.delete(recursive: true);
    });
    var capturedRequest = false;
    final pairing = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        capturedRequest = true;
        return http.Response(
          jsonEncode(<String, dynamic>{'error': 'fixture code conflict'}),
          409,
        );
      }),
    );

    final result = await pairing.createPairingCode(
      const DirectSyncSettings(
        apiBaseUrl: 'https://coordination.example.invalid',
        peerDeviceId: '',
      ),
    );

    expect(capturedRequest, isTrue);
    expect(result.ok, isFalse);
    expect(result.code, isEmpty);
    expect(result.message, contains('fixture code conflict'));
  });
}
