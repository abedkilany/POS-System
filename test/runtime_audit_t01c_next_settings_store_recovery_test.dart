import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _LoopbackHttpOverrides extends HttpOverrides {}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  fail('SYS-005 mounted Settings recovery did not settle');
}

Future<void> _enterBackupRestore(WidgetTester tester, M03Fixture fixture) async {
  await tester.pumpWidget(
    m03App(
      Scaffold(
        body: SettingsPage(
          store: fixture.store,
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 250));
  final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
  final backupNav = find.text(tr.text('backup_restore')).first;
  await tester.ensureVisible(backupNav);
  await tester.tap(backupNav);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<Map<String, dynamic>> _readSettingsJson(
  M03Fixture fixture,
  String key,
) async {
  final rows = await fixture.database.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  expect(rows, hasLength(1));
  return jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-NEXT-SYS-005 Settings confirmation recovers Host data through claim and relay into SQLite',
    (tester) => HttpOverrides.runWithHttpOverrides(() async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final directory = await Directory.systemTemp.createTemp('t01c-sys005-settings-');
      final databaseFile = File('${directory.path}/settings-recovery.sqlite');
      final secureValues = <String, String>{};
      late M03Fixture fixture;
      HttpServer? authority;
      final sockets = <WebSocket>[];
      addTearDown(() async {
        for (final socket in sockets) {
          await socket.close();
        }
        await authority?.close(force: true);
        await fixture.close();
        await directory.delete(recursive: true);
      });

      fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile, secureStorageValues: secureValues),
      ))!;
      final store = fixture.store;
      final currentDeviceId = store.sync.deviceId;
      final previousIdentity = store.runtime.identity;
      expect(previousIdentity.hostDeviceId, currentDeviceId);
      expect(store.security.hasPermission(AppPermission.syncManage), isTrue);
      expect(store.security.hasPermission(AppPermission.backupManage), isTrue);

      await tester.runAsync(() async {
        await AccountAuthCache.saveStrict(const AccountAuthCache(
          mode: 'login',
          accountId: 't01c-sys005-settings-account',
          storeId: 'ST-M03AUDIT',
          branchId: 'BR-M03AUDIT',
          subscriptionStatus: 'active',
          username: 'owner',
          storeName: 'M03 isolated store',
          accountToken: 't01c-sys005-settings-account-token',
          refreshToken: 't01c-sys005-settings-refresh-token',
          directSyncEnabled: true,
        ));
      });

      final snapshotIdentity = previousIdentity.copyWith(
        hostDeviceId: currentDeviceId,
        deviceToken: 't01c-sys005-authority-device-token',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
      );
      await tester.runAsync(() => store.runtime.recoverExistingStoreIdentity(
            storeId: snapshotIdentity.storeId,
            branchId: snapshotIdentity.branchId,
            hostDeviceId: currentDeviceId,
            deviceToken: snapshotIdentity.deviceToken,
            deviceRole: DeviceRole.host,
            syncMode: SyncMode.directConnected,
          ));
      final snapshotProduct = Product(
        id: 'T01C-SYS005-SETTINGS-PRODUCT',
        name: 'Authority snapshot product',
        code: 'T01C-SYS005',
        price: 31,
        cost: 12,
        stock: 27,
        category: 'Settings recovery witness',
      );
      await tester.runAsync(() => store.catalog.addOrUpdateProduct(snapshotProduct));
      final chunks = await tester.runAsync(
        () => store.sync.exportSnapshotChunks(kind: 'full_store'),
      );
      expect(chunks, isNotEmpty);
      final snapshotChunks = chunks!;
      final manifest = Map<String, dynamic>.from(
        snapshotChunks.first['snapshotManifest'] as Map,
      );

      await tester.runAsync(() => store.runtime.recoverExistingStoreIdentity(
            storeId: previousIdentity.storeId,
            branchId: previousIdentity.branchId,
            hostDeviceId: previousIdentity.hostDeviceId,
            deviceToken: previousIdentity.deviceToken,
            controlPlaneTenantId: previousIdentity.controlPlaneTenantId,
            deviceRole: previousIdentity.deviceRole,
            syncMode: previousIdentity.syncMode,
          ));
      await tester.runAsync(() => store.catalog.addOrUpdateProduct(
            snapshotProduct.copyWith(name: 'Local pre-recovery product'),
          ));
      await tester.runAsync(LocalDatabaseService.flushPendingWrites);

      authority = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      final claimBodies = <Map<String, dynamic>>[];
      final relayKinds = <String>[];
      var ticketRequests = 0;
      var heartbeatRequests = 0;
      final snapshotGeneration = 't01c-sys005-settings-generation';
      authority!.listen((request) async {
        if (WebSocketTransformer.isUpgradeRequest(request)) {
          final socket = await WebSocketTransformer.upgrade(request);
          sockets.add(socket);
          socket.listen((raw) {
            final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
            final kind = (packet['requestKind'] ?? '').toString();
            if (kind.isEmpty) {
              relayKinds.add((packet['type'] ?? '').toString());
              return;
            }
            relayKinds.add(kind);
            final response = <String, Object?>{
              'type': 'relay_response',
              'requestId': packet['requestId'],
              'ok': true,
            };
            if (kind == 'direct_snapshot_manifest') {
              response.addAll(<String, Object?>{
                'jobId': snapshotChunks.first['jobId'],
                'snapshotManifest': manifest,
                'totalChunks': snapshotChunks.length,
                'snapshotFormat': snapshotChunks.first['snapshotFormat'],
                'snapshotVersion': snapshotChunks.first['snapshotVersion'],
                'snapshotKind': 'full_store',
                'syncGeneratedAt': snapshotChunks.first['generatedAt'],
                'syncGeneratedSequence': 1,
                'hostSnapshotGeneration': snapshotGeneration,
                'snapshotGeneration': snapshotGeneration,
              });
            } else if (kind == 'direct_snapshot_chunk') {
              final ordinal = (packet['ordinal'] as num).toInt();
              response.addAll(<String, Object?>{
                'ordinal': ordinal,
                'totalChunks': snapshotChunks.length,
                'chunk': snapshotChunks[ordinal],
              });
            }
            socket.add(jsonEncode(response));
          });
          return;
        }

        final body = request.method == 'POST'
            ? jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>
            : <String, dynamic>{};
        if (request.uri.path == '/api/sync/recovery/claim') {
          claimBodies.add(body);
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'branchId': 'BR-M03AUDIT',
            'hostDeviceId': currentDeviceId,
            'deviceToken': 't01c-sys005-authority-device-token',
            'username': 'owner',
            'storeName': 'M03 isolated store',
            'storeSlug': 'm03audit',
            'directSyncEnabled': true,
            'snapshotGeneration': snapshotGeneration,
          }));
        } else if (request.uri.path == '/api/sync/realtime-ticket') {
          ticketRequests++;
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"t01c-sys005-ticket"}');
        } else if (request.uri.path == '/api/sync/host-heartbeat') {
          heartbeatRequests++;
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ok":true}');
        } else {
          request.response.statusCode = HttpStatus.notFound;
          request.response.write('{}');
        }
        await request.response.close();
      });
      await tester.runAsync(() => VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${authority!.port}',
          ).save());

      await _enterBackupRestore(tester, fixture);
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final recoverButton = find.text(tr.text('recover_store_data')).last;
      expect(recoverButton, findsOneWidget);
      await tester.ensureVisible(recoverButton);
      await tester.tap(recoverButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(tr.text('recover_store_data')).last, findsOneWidget);
      expect(find.text(tr.text('store_id_label') + ': ST-M03AUDIT'), findsOneWidget);
      final confirm = find.text(tr.text('recover')).last;
      await tester.tap(confirm);
      await _waitFor(
        tester,
        () => find.text('Current Store recovered successfully.').evaluate().isNotEmpty,
      );
      await tester.runAsync(LocalDatabaseService.flushPendingWrites);

      expect(claimBodies, hasLength(1));
      expect(claimBodies.single['storeId'], 'ST-M03AUDIT');
      expect(claimBodies.single['branchId'], 'BR-M03AUDIT');
      expect(claimBodies.single['deviceId'], currentDeviceId);
      expect(claimBodies.single['requestId'], isNotEmpty);
      expect(relayKinds, containsAll(<String>[
        'direct_snapshot_manifest',
        'direct_snapshot_chunk',
        'direct_snapshot_release',
      ]));
      expect(ticketRequests, greaterThanOrEqualTo(1));
      expect(heartbeatRequests, 1);

      final durableIdentity = await _readSettingsJson(fixture, 'app_identity_v1');
      final durableProductRows = await fixture.database.customSelect(
        'SELECT payload_json FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('T01C-SYS005-SETTINGS-PRODUCT'),
        ],
      ).get();
      expect(durableIdentity['storeId'], 'ST-M03AUDIT');
      expect(durableIdentity['branchId'], 'BR-M03AUDIT');
      expect(durableIdentity['hostDeviceId'], currentDeviceId);
      expect(durableIdentity['deviceToken'], 't01c-sys005-authority-device-token');
      expect(durableProductRows, hasLength(1));
      final durableProduct = jsonDecode(
        durableProductRows.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(durableProduct['name'], snapshotProduct.name);
      expect(store.catalog.productById(snapshotProduct.id)?.name, snapshotProduct.name);
    }, _LoopbackHttpOverrides()),
  );
}
