import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Settings LAN connect claims the Host pairing code and saves client transport state',
    (tester) async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
      const pairingCode = 'M03-LAN-PAIR-42';
      const deviceToken = 'm03-lan-client-token-42';
      final beforeIdentity = fixture.store.runtime.identity;
      final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
        kind: 'full_store',
      );
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      final requests = <String>[];
      Map<String, dynamic>? claimRequest;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests.add(request.uri.path);
        if (request.uri.path == '/pairing/claim') {
          claimRequest =
              jsonDecode(await utf8.decoder.bind(request).join())
                  as Map<String, dynamic>;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': beforeIdentity.storeId,
            'branchId': beforeIdentity.branchId,
            'hostDeviceId': beforeIdentity.hostDeviceId,
            'deviceId': beforeIdentity.deviceId,
            'deviceToken': deviceToken,
          }));
        } else if (request.uri.path == '/snapshot/manifest') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'snapshotManifest': snapshot['snapshotManifest'],
            'totalChunks': snapshot['totalChunks'],
            'snapshotFormat': snapshot['snapshotFormat'],
            'snapshotVersion': snapshot['snapshotVersion'],
            'snapshotKind': snapshot['snapshotKind'],
            'syncGeneratedAt': snapshot['syncGeneratedAt'],
            'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
            'snapshotGeneration': snapshot['snapshotGeneration'],
            'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
            'restoreCommandId': snapshot['restoreCommandId'],
            'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
          }));
        } else if (request.uri.path == '/snapshot/chunk') {
          final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'chunk': chunks[ordinal],
            'ordinal': ordinal,
            'totalChunks': chunks.length,
          }));
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm03-w1-lan-pair-manager',
          fullName: 'M03 LAN pairing manager',
          username: 'm03-lan-pair-manager',
          passwordHash: '',
          roleId: 'm03-w1-lan-pair-manager',
        ),
        currentRole: 'm03-w1-lan-pair-manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.syncView,
          AppPermission.syncManage,
        },
        rememberLogin: false,
      );
      m03UseWideView(tester);
      await tester.pumpWidget(m03App(SettingsPage(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('sync')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ExpansionTile, tr.text('lan_sync')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(OutlinedButton, tr.text('connect_to_store')),
      );
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      final fields = find.descendant(of: dialog, matching: find.byType(TextField));
      await tester.enterText(fields.at(0), '127.0.0.1');
      await tester.enterText(fields.at(1), server.port.toString());
      await tester.enterText(fields.at(2), pairingCode);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final afterIdentity = fixture.store.runtime.identity;
      final persistedIdentity = AppIdentity.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(LocalDatabaseService.getString('app_identity_v1')!) as Map,
        ),
      );
      final lan = LanSyncSettings.load();
      expect(requests.first, '/pairing/claim');
      expect(claimRequest, containsPair('code', pairingCode));
      expect(claimRequest, containsPair('deviceId', beforeIdentity.deviceId));
      expect(requests, contains('/snapshot/manifest'));
      expect(
        requests.where((path) => path == '/snapshot/chunk'),
        hasLength(chunks.length),
      );
      expect(afterIdentity.storeId, beforeIdentity.storeId);
      expect(afterIdentity.branchId, beforeIdentity.branchId);
      expect(afterIdentity.hostDeviceId, beforeIdentity.hostDeviceId);
      expect(afterIdentity.deviceRole, DeviceRole.client);
      expect(afterIdentity.deviceToken, deviceToken);
      expect(persistedIdentity.hostDeviceId, beforeIdentity.hostDeviceId);
      expect(persistedIdentity.deviceToken, deviceToken);
      expect(lan.mode, LanSyncDeviceMode.client);
      expect(lan.setupComplete, isTrue);
      expect(lan.host, '127.0.0.1');
      expect(lan.port, server.port);
      expect(fixture.store.sync.activeSyncTransportNormalized, 'lan');
    },
  );
}
