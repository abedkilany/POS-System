import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _SupplierCsvPicker extends FilePicker {
  _SupplierCsvPicker(this.result);

  final FilePickerResult result;
  int calls = 0;
  FileType? requestedType;
  List<String>? allowedExtensions;
  bool? requestedWithData;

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
  }) async {
    calls += 1;
    requestedType = type;
    this.allowedExtensions = allowedExtensions;
    requestedWithData = withData;
    return result;
  }
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets(
    'AUD-T01C-M02-W2-PRD-025-SY-01 supplier CSV import writes its exact sync payload',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const productId = 'w2-prd-025-csv-product';
      const supplierId = 'w2-prd-025-csv-supplier';
      const csv = 'supplier,cost,currency,supplierSku,minQty,leadDays,notes\n'
          'W2 CSV Supplier,2.75,LBP,SKU-CSV-25,5,7,steady stock\n';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'W2-PRD-025-CSV',
          name: 'Supplier CSV target',
          stock: 0,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'W2 CSV Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      final file = PlatformFile(
        name: 'supplier-prices.csv',
        size: utf8.encode(csv).length,
        bytes: Uint8List.fromList(utf8.encode(csv)),
      );
      final picker = _SupplierCsvPicker(FilePickerResult(<PlatformFile>[file]));
      final priorPicker = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = priorPicker);

      await store.security.applySessionUser(
        activeUser: store.security.activeUser!.copyWith(
          roleId: 'w2-prd025-csv-manager',
          extraPermissions: const <String>{
            AppPermission.productsManage,
            AppPermission.suppliersManage,
          },
        ),
        currentRole: 'W2 PRD025 CSV Manager',
        permissions: const <String>{
          AppPermission.productsManage,
          AppPermission.suppliersManage,
        },
        rememberLogin: false,
      );

      final db = SqliteMigrationManager.database!;
      final priceRowsBefore = await BusinessSqliteStore.readSupplierProductPrices(db);
      final scopedPriceCountBefore = priceRowsBefore
          .where((row) => row.productId == productId && row.supplierId == supplierId)
          .length;
      final syncEventsBefore = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'supplier_product_price'",
      ).getSingle()).read<int>('n');

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: ProductsPage(store: store)),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Supplier CSV target'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final importButton = find.widgetWithText(OutlinedButton, tr.text('csv'));
      await tester.scrollUntilVisible(
        importButton,
        260,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(importButton);
      await tester.pumpAndSettle();
      expect(picker.calls, 1);
      expect(picker.requestedType, FileType.custom);
      expect(picker.allowedExtensions, <String>['csv']);
      expect(picker.requestedWithData, isTrue);

      final saveButton = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.scrollUntilVisible(
        saveButton,
        260,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      final priceRowsAfter = await BusinessSqliteStore.readSupplierProductPrices(db);
      final imported = priceRowsAfter.singleWhere(
        (row) => row.productId == productId && row.supplierId == supplierId,
      );
      expect(priceRowsAfter.where((row) =>
          row.productId == productId && row.supplierId == supplierId), hasLength(1));
      expect(imported.cost, 2.75);
      expect(imported.currency, 'LBP');
      expect(imported.supplierSku, 'SKU-CSV-25');
      expect(imported.minOrderQty, 5);
      expect(imported.leadTimeDays, 7);
      expect(imported.notes, 'steady stock');
      expect(imported.isPreferred, isTrue);

      final event = await db.customSelect(
        "SELECT id, operation, payload_json, is_synced FROM sync_events "
        "WHERE entity_type = 'supplier_product_price' AND entity_id = ? "
        'ORDER BY sequence DESC LIMIT 1',
        variables: <Variable<Object>>[Variable<String>(imported.id)],
      ).getSingle();
      expect(event.read<String>('operation'), 'create');
      expect(event.read<int>('is_synced'), 0);
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['id'], imported.id);
      expect(payload['productId'], productId);
      expect(payload['supplierId'], supplierId);
      expect(payload['cost'], 2.75);
      expect(payload['currency'], 'LBP');
      expect(payload['supplierSku'], 'SKU-CSV-25');
      expect(payload['minOrderQty'], 5);
      expect(payload['leadTimeDays'], 7);
      expect(payload['notes'], 'steady stock');
      expect(payload['isPreferred'], isTrue);
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'supplier_product_price'",
        ).getSingle()).read<int>('n'),
        syncEventsBefore + 1,
      );
      final eventId = event.read<String>('id');
      expect(
        (await db.customSelect(
          'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle()).read<int>('n'),
        1,
      );
      expect(
        (await db.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(eventId)],
        ).getSingle()).read<int>('n'),
        1,
      );
      expect(scopedPriceCountBefore, 0);
    },
  );
}
