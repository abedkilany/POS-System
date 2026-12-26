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
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _RestartBackupPicker extends FilePicker {
  _RestartBackupPicker(this.bytes);

  final Uint8List bytes;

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
          name: 'direct-host-backup-restart.json',
          size: bytes.length,
          bytes: bytes,
        ),
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct backup-import product and settled Host queue survive reopen',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'm03-direct-backup-import-restart-',
      );
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final databaseFile = File('${directory.path}/host.sqlite');
      final source = (await tester.runAsync(M03Fixture.open))!;
      await source.store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w1-import-restart-product',
          code: 'M03-IMPORT-RESTART',
          name: 'Imported product survives restart',
          price: 29,
          cost: 11,
          stock: 0,
          category: 'M03 Direct import restart',
        ),
      );
      final backup = await source.store.recovery.exportBackupJson();
      await tester.runAsync(source.close);
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final store = fixture.store;
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(syncMode: SyncMode.directConnected),
      );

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
          request.response.write('{"ticket":"m03-import-restart-ticket"}');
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
        '{"accountToken":"m03-w1-import-restart-account","directSyncEnabled":true}',
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();
      expect(store.sync.pendingChangesForTarget('host'), isEmpty);

      final priorPicker = FilePicker.platform;
      FilePicker.platform = _RestartBackupPicker(
        Uint8List.fromList(utf8.encode(backup)),
      );
      addTearDown(() => FilePicker.platform = priorPicker);
      Future<void>? importFuture;
      await tester.pumpWidget(m03App(Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              importFuture = SettingsBackupActions.importBackupFile(
                context,
                store,
              );
            },
            child: const Text('Import backup and publish Host state'),
          ),
        ),
      )));
      await tester.tap(find.text('Import backup and publish Host state'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), M03Fixture.ownerPassword);
      final tr = AppLocalizations.of(
        tester.element(find.text('Import backup and publish Host state')),
      );
      await tester.tap(find.text(tr.text('verify')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('restore')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => importFuture!);
      final publication = await tester.runAsync(
        () => hostPublish.future.timeout(const Duration(seconds: 10)),
      );

      expect(publication!['changed'], isTrue);
      expect(publication['relayKind'], 'host_publish');
      expect(publication['pendingRequests'], greaterThan(0));
      expect(
        store.catalog.products
            .singleWhere(
                (product) => product.id == 'm03-w1-import-restart-product')
            .name,
        'Imported product survives restart',
      );
      expect(store.sync.pendingChangesForTarget('host'), isEmpty);

      await tester.pumpWidget(m03App(const SizedBox.shrink()));
      await fixture.close();
      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(reopened.close);
      expect(
        reopened.store.catalog.products
            .singleWhere(
                (product) => product.id == 'm03-w1-import-restart-product')
            .name,
        'Imported product survives restart',
      );
      expect(reopened.store.sync.pendingChangesForTarget('host'), isEmpty);
      expect(reopened.store.runtime.identity.syncMode, SyncMode.directConnected);
      final physicalProducts = await reopened.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle();
      final physicalRows =
          jsonDecode(physicalProducts.read<String>('value')) as List<dynamic>;
      final physicalProduct = physicalRows.singleWhere(
        (row) => row['id'] == 'm03-w1-import-restart-product',
      );
      expect(physicalProduct, containsPair('code', 'M03-IMPORT-RESTART'));
      expect(
        physicalProduct,
        containsPair('name', 'Imported product survives restart'),
      );
      expect(physicalProduct, containsPair('price', 29));
      expect(physicalProduct, containsPair('cost', 11));
    },
  );
}
