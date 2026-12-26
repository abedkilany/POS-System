import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _BackupImportPicker extends FilePicker {
  _BackupImportPicker(this.jsonBytes);

  final Uint8List jsonBytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'direct-host-import.json',
          size: jsonBytes.length,
          bytes: jsonBytes,
        ),
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Host backup import publishes pending authority through Direct relay',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final store = fixture.store;
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(syncMode: SyncMode.directConnected),
      );
      await store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w1-import-direct-product',
          code: 'M03-IMPORT-DIRECT',
          name: 'Before imported snapshot',
          price: 17,
          cost: 6,
          stock: 0,
          category: 'M03 Direct backup import',
        ),
      );
      final backup = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      final products = (backup['products'] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      products.singleWhere(
        (row) => row['id'] == 'm03-w1-import-direct-product',
      )['name'] = 'Imported snapshot value';
      backup['products'] = products;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final hostPublish = Completer<Map<String, dynamic>>();
      server.listen((request) async {
        if (request.uri.path == '/api/sync/realtime' &&
            WebSocketTransformer.isUpgradeRequest(request)) {
          final socket = await WebSocketTransformer.upgrade(request);
          socket.add('{"type":"realtime_welcome"}');
          socket.listen((message) {
            final payload = jsonDecode(message as String)
                as Map<String, dynamic>;
            if (payload['type'] == 'sync_changed' &&
                payload['relayKind'] == 'host_publish' &&
                !hostPublish.isCompleted) {
              hostPublish.complete(payload);
            }
          });
          return;
        }
        if (request.uri.path == '/api/sync/realtime-ticket') {
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ticket":"m03-import-ticket"}');
        } else if (request.uri.path == '/api/sync/host-heartbeat' ||
            request.uri.path == '/api/sync/devices') {
          await utf8.decoder.bind(request).join();
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ok":true}');
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'm03-import-direct-token',
          'directSyncEnabled': true,
        }),
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();

      Future<void>? importFuture;
      final priorPicker = FilePicker.platform;
      FilePicker.platform = _BackupImportPicker(
        Uint8List.fromList(utf8.encode(jsonEncode(backup))),
      );
      addTearDown(() => FilePicker.platform = priorPicker);
      await tester.pumpWidget(m03App(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              importFuture = SettingsBackupActions.importBackupFile(
                context,
                store,
              );
            },
            child: const Text('Import Host backup'),
          ),
        ),
      )));
      await tester.tap(find.text('Import Host backup'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), M03Fixture.ownerPassword);
      final tr = AppLocalizations.of(
        tester.element(find.text('Import Host backup')),
      );
      await tester.tap(find.text(tr.text('verify')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('restore')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => importFuture!);

      final payload = await tester.runAsync(
        () => hostPublish.future.timeout(const Duration(seconds: 10)),
      );
      expect(payload!['changed'], isTrue);
      expect(payload['storeId'], store.runtime.identity.storeId);
      expect(payload['branchId'], store.runtime.identity.branchId);
      expect(payload['latestSequence'], store.sync.latestStoredAuthoritativeSequence);
      expect(payload['pendingRequests'], greaterThan(0));
      expect(payload['relayKind'], 'host_publish');
      expect(
        store.catalog.products
            .singleWhere((product) => product.id == 'm03-w1-import-direct-product')
            .name,
        'Imported snapshot value',
      );
      expect(store.sync.pendingChangesForTarget('host'), isEmpty);
      await fixture.close();
    },
  );
}
