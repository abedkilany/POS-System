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

class _PublishFailureBackupPicker extends FilePicker {
  _PublishFailureBackupPicker(this.bytes);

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
          name: 'host-import-after-relay-failure.json',
          size: bytes.length,
          bytes: bytes,
        ),
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'failed Direct ticket leaves imported backup state locally durable',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final store = fixture.store;
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(syncMode: SyncMode.directConnected),
      );
      await store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w1-import-ticket-failure-product',
          code: 'M03-IMPORT-TICKET-FAIL',
          name: 'Before imported state',
          price: 23,
          cost: 8,
          stock: 0,
          category: 'M03 Direct import failure',
        ),
      );
      final backup = jsonDecode(await store.recovery.exportBackupJson())
          as Map<String, dynamic>;
      final products = (backup['products'] as List<dynamic>)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      products.singleWhere(
        (row) => row['id'] == 'm03-w1-import-ticket-failure-product',
      )['name'] = 'Imported state survives relay failure';
      backup['products'] = products;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var ticketCalls = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/realtime-ticket') {
          ticketCalls += 1;
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.write('{"error":"injected relay ticket failure"}');
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        '{"accountToken":"m03-w1-import-ticket-account","directSyncEnabled":true}',
      );
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();

      final priorPicker = FilePicker.platform;
      FilePicker.platform = _PublishFailureBackupPicker(
        Uint8List.fromList(utf8.encode(jsonEncode(backup))),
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
            child: const Text('Import backup with Direct publish failure'),
          ),
        ),
      )));
      await tester.tap(find.text('Import backup with Direct publish failure'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), M03Fixture.ownerPassword);
      final tr = AppLocalizations.of(
        tester.element(find.text('Import backup with Direct publish failure')),
      );
      await tester.tap(find.text(tr.text('verify')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('restore')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => importFuture!);

      expect(ticketCalls, 1);
      expect(
        store.catalog.products
            .singleWhere((product) =>
                product.id == 'm03-w1-import-ticket-failure-product')
            .name,
        'Imported state survives relay failure',
      );
      final persisted = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle();
      final persistedProducts =
          jsonDecode(persisted.read<String>('value')) as List<dynamic>;
      final persistedProduct = persistedProducts.singleWhere(
        (row) => row['id'] == 'm03-w1-import-ticket-failure-product',
      );
      expect(persistedProduct['name'], 'Imported state survives relay failure');
      await fixture.close();
    },
  );
}
