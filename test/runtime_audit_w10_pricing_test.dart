import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/services/price_list_pdf_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/supplier_product_price.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _W10CsvPicker extends FilePicker {
  _W10CsvPicker(this.csv);

  final String csv;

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
  }) async => FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'w10_supplier_prices.csv',
          size: utf8.encode(csv).length,
          bytes: Uint8List.fromList(utf8.encode(csv)),
        ),
      ]);
}

class _W10ConcurrentCsvPicker extends FilePicker {
  final requests = <Completer<FilePickerResult?>>[];

  FilePickerResult _result(String csv) => FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'w10_supplier_prices.csv',
          size: utf8.encode(csv).length,
          bytes: Uint8List.fromList(utf8.encode(csv)),
        ),
      ]);

  void completeRequest(int index, String csv) =>
      requests[index].complete(_result(csv));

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
  }) {
    final request = Completer<FilePickerResult?>();
    requests.add(request);
    return request.future;
  }
}

Widget _saleHarness(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-W10-PRICE-003 covers physical rows; AUD-T01C-W10-PRICE-004 and AUD-T01C-W10-PRICE-006 cover replay.
  test('base and named price tiers persist independently and identical replay is a no-op', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-tier-product', code: 'W10-TIER', stock: 4, price: 14, cost: 5));

    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-tier-product', unitId: 'base', amount: 14,
      currencyCode: 'usd');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale', amount: 11,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale_bulk', amount: 9,
      currencyCode: 'USD');
    final beforeReplay = await store.catalog.productPriceHistoryForProduct(
      'w10-tier-product');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale', amount: 11,
      currencyCode: ' usd ');

    expect(store.catalog.defaultProductPriceFor('w10-tier-product')!.baseAmount,
        14);
    expect(store.catalog.productPriceFor('w10-tier-product', 'wholesale')!
        .baseAmount, 11);
    expect(store.catalog.productPriceFor('w10-tier-product', 'wholesale_bulk')!
        .baseAmount, 9);
    expect((await store.catalog.productPriceHistoryForProduct(
      'w10-tier-product')).length, beforeReplay.length);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      "SELECT price_list_id, base_amount, base_currency_code FROM product_prices "
      "WHERE product_id = 'w10-tier-product' ORDER BY price_list_id").get();
    expect(persisted.map((row) => row.data['price_list_id']).toSet(),
        {'retail', 'wholesale', 'wholesale_bulk'});
    expect(persisted.singleWhere((row) => row.data['price_list_id'] == 'wholesale')
        .data['base_amount'], 11);
    expect(persisted.singleWhere((row) => row.data['price_list_id'] == 'wholesale')
        .data['base_currency_code'], 'USD');
  });

  // AUD-T01C-W10-PRICE-001 covers invalid boundary rejection;
  // AUD-T01C-W10-PRICE-077 covers default-price failure atomicity;
  // AUD-T01C-W10-PRICE-083 covers named wholesale-price failure atomicity.
  test('invalid price inputs leave both price and history unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-invalid-price', code: 'W10-INVALID', stock: 0, price: 20));
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-invalid-price', priceListId: 'wholesale', amount: 15,
      currencyCode: 'USD');
    final price = store.catalog.defaultProductPriceFor('w10-invalid-price')!;
    final beforeHistory = await store.catalog.productPriceHistoryForProduct(
      'w10-invalid-price');
    for (final amount in <double>[-0.01, double.nan, double.infinity]) {
      await expectLater(store.catalog.setDefaultProductBasePrice(
        productId: 'w10-invalid-price', unitId: 'base', amount: amount,
        currencyCode: 'USD'), throwsArgumentError);
      await expectLater(store.catalog.setProductBasePriceForList(
        productId: 'w10-invalid-price', priceListId: 'wholesale', amount: amount,
        currencyCode: 'USD'), throwsArgumentError);
    }
    expect(store.catalog.defaultProductPriceFor('w10-invalid-price')!.id,
        price.id);
    expect(store.catalog.defaultProductPriceFor('w10-invalid-price')!.baseAmount,
        20);
    expect(store.catalog.productPriceFor('w10-invalid-price', 'wholesale')!
        .baseAmount, 15);
    expect((await store.catalog.productPriceHistoryForProduct(
      'w10-invalid-price')).length, beforeHistory.length);
  });

  // AUD-T01C-W10-PRICE-037 covers default rounding; AUD-T01C-W10-PRICE-038 covers named-tier rounding.
  test('default and named price tiers round to configured currency precision', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-rounding', code: 'W10-ROUND', stock: 0, price: 1.24));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-rounding', unitId: 'base', amount: 1.237,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-rounding', priceListId: 'wholesale', amount: 8.123,
      currencyCode: 'USD');
    expect(store.catalog.defaultProductPriceFor('w10-rounding')!.baseAmount,
        1.24);
    expect(store.catalog.productPriceFor('w10-rounding', 'wholesale')!
        .baseAmount, 8.12);
  });

  // AUD-T01C-W10-PRICE-013 covers override storage; AUD-T01C-W10-PRICE-014 covers replay;
  // AUD-T01C-W10-PRICE-015 covers deactivation; AUD-T01C-W10-PRICE-016 covers repeated removal.
  // AUD-T01C-W10-PRICE-032 covers boundaries; AUD-T01C-W10-PRICE-033 covers concurrent edits;
  // AUD-T01C-W10-PRICE-034 covers fresh-store reads; AUD-T01C-W10-PRICE-035 covers reload persistence;
  // AUD-T01C-W10-PRICE-041 covers concurrent removals; AUD-T01C-W10-PRICE-042 covers a missing deletion target;
  // AUD-T01C-W10-PRICE-044 checks
  // that this no-op does not mutate the existing override.
  test('currency override update and removal preserve the base tier', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-override', code: 'W10-OVERRIDE', stock: 0, price: 10));
    final retail = store.catalog.defaultProductPriceFor('w10-override')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: retail.id, currencyCode: 'eur', amount: 8.25);
    final first = store.catalog.productPriceOverrideFor(retail, 'EUR')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: retail.id, currencyCode: ' EUR ', amount: 8.5);
    await Future.wait(<Future<void>>[
      store.catalog.setProductPriceOverride(
        productPriceId: retail.id, currencyCode: 'EUR', amount: 8.5),
      store.catalog.setProductPriceOverride(
        productPriceId: retail.id, currencyCode: 'GBP', amount: 7.5),
    ]);
    final updated = store.catalog.productPriceOverrideFor(retail, 'eur')!;
    expect(updated.id, first.id);
    expect(updated.amount, 8.5);
    expect(store.catalog.productPriceOverrideFor(retail, 'GBP')!.amount, 7.5);
    await store.catalog.removeProductPriceOverride('w10-missing-price-id', 'EUR');
    expect(store.catalog.productPriceOverrideFor(retail, 'EUR')!.isActive, isTrue);
    final persistedOverride = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, is_active FROM product_price_overrides "
      "WHERE product_price_id = '${retail.id}' AND currency_code = 'EUR'").getSingle();
    expect(persistedOverride.data['amount'], 8.5);
    expect(persistedOverride.data['is_active'], 1);
    await Future.wait(<Future<void>>[
      store.catalog.removeProductPriceOverride(retail.id, 'eur'),
      store.catalog.removeProductPriceOverride(retail.id, 'gbp'),
    ]);
    expect(store.catalog.productPriceOverrideFor(retail, 'EUR')!.isActive, isFalse);
    expect(store.catalog.productPriceOverrideFor(retail, 'GBP')!.isActive, isFalse);
    await store.catalog.removeProductPriceOverride(retail.id, 'eur');
    expect(store.catalog.productPriceOverrideFor(retail, 'EUR')!.isActive, isFalse);
    expect(store.catalog.defaultProductPriceFor('w10-override')!.baseAmount, 10);
    final persistedRemoved = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, is_active FROM product_price_overrides "
      "WHERE product_price_id = '${retail.id}' AND currency_code = 'EUR'").getSingle();
    expect(persistedRemoved.data['amount'], 8.5);
    expect(persistedRemoved.data['is_active'], 0);
    await store.catalog.removeProductPriceOverride('w10-missing-price-id', 'EUR');
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(reloaded.catalog.productPriceOverrideFor(
      reloaded.catalog.defaultProductPriceFor('w10-override')!, 'EUR')!.isActive,
        isFalse);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-032 tests currency override input boundaries;
  // AUD-T01C-W10-PRICE-043 checks failure atomicity for rejected values.
  test('invalid currency override amounts do not replace a valid override', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-invalid-override', code: 'W10-INVALID-OVERRIDE',
      stock: 0, price: 10));
    final price = store.catalog.defaultProductPriceFor('w10-invalid-override')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: price.id, currencyCode: 'EUR', amount: 5);
    for (final amount in <double>[-1, double.nan, double.infinity]) {
      await expectLater(store.catalog.setProductPriceOverride(
        productPriceId: price.id, currencyCode: 'EUR', amount: amount),
        throwsArgumentError);
    }
    expect(store.catalog.productPriceOverrideFor(price, 'EUR')!.amount, 5);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount FROM product_price_overrides "
      "WHERE product_price_id = '${price.id}' AND currency_code = 'EUR'")
      .getSingle();
    expect(persisted.data['amount'], 5);
  });

  // AUD-T01C-W10-PRICE-025 covers persistence; AUD-T01C-W10-PRICE-026 covers concurrent writes;
  // AUD-T01C-W10-PRICE-027 covers a missing delete; AUD-T01C-W10-PRICE-029 covers failed validation atomicity;
  // AUD-T01C-W10-PRICE-030 covers supplier write sync; AUD-T01C-W10-PRICE-031
  // covers supplier deletion sync; AUD-T01C-W10-PRICE-081 covers reload;
  // AUD-T01C-W10-PRICE-082 covers repeated deletion;
  // AUD-T01C-W10-PRICE-088 covers missing-delete atomicity;
  // AUD-T01C-W10-PRICE-089 covers persisted deletion after reload;
  // AUD-T01C-W10-PRICE-090 covers supplier-price create replay.
  test('supplier price update retains a history step and deleting one supplier does not delete another', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-supplier-product', code: 'W10-SUP', stock: 0, price: 10));
    final a = SupplierProductPrice(id: 'w10-supplier-a',
      productId: 'w10-supplier-product', supplierId: 'supplier-a', cost: 3,
      currency: 'USD', isPreferred: true);
    final b = SupplierProductPrice(id: 'w10-supplier-b',
      productId: 'w10-supplier-product', supplierId: 'supplier-b', cost: 4,
      currency: 'USD');
    await Future.wait(<Future<void>>[
      store.commerce.addOrUpdateSupplierProductPrice(a),
      store.commerce.addOrUpdateSupplierProductPrice(b),
    ]);
    final versionBeforeReplay = (await SqliteMigrationManager.database!
        .customSelect("SELECT version FROM supplier_product_prices "
            "WHERE id = 'w10-supplier-a'").getSingle()).data['version'];
    await store.commerce.addOrUpdateSupplierProductPrice(a);
    final versionAfterReplay = (await SqliteMigrationManager.database!
        .customSelect("SELECT version FROM supplier_product_prices "
            "WHERE id = 'w10-supplier-a'").getSingle()).data['version'];
    expect(versionAfterReplay, versionBeforeReplay);
    final replayedSupplierRows = await SqliteMigrationManager.database!
        .customSelect("SELECT id FROM supplier_product_prices "
            "WHERE product_id = 'w10-supplier-product' "
            "AND supplier_id = 'supplier-a' AND deleted_at = ''").get();
    expect(replayedSupplierRows.map((row) => row.data['id']), ['w10-supplier-a']);
    final beforeRejectedEdit = store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a')!;
    await expectLater(store.commerce.addOrUpdateSupplierProductPrice(
      beforeRejectedEdit.copyWith(cost: -1)), throwsArgumentError);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a')!.cost, 3);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a')!
        .priceHistory, isEmpty);
    await store.commerce.addOrUpdateSupplierProductPrice(a.copyWith(cost: 3.5));

    final updated = store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a')!;
    expect(updated.cost, 3.5);
    expect(updated.priceHistory.last.oldCost, 3);
    expect(updated.priceHistory.last.newCost, 3.5);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    await store.commerce.deleteSupplierProductPrice('w10-no-such-supplier-price');
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    final persistedSupplierPrice = await SqliteMigrationManager.database!
        .customSelect("SELECT cost, currency FROM supplier_product_prices "
            "WHERE id = 'w10-supplier-a'").getSingle();
    expect(persistedSupplierPrice.data['cost'], 3.5);
    expect(persistedSupplierPrice.data['currency'], 'USD');
    await store.commerce.deleteSupplierProductPrice(a.id);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a'), isNull);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    await store.commerce.deleteSupplierProductPrice(a.id);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a'), isNull);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    final supplierSync = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events WHERE entity_type = 'supplier_product_price' "
      "AND entity_id = 'w10-supplier-a' ORDER BY sequence").get();
    expect(supplierSync.map((row) => row.data['operation']),
        ['create', 'update', 'delete']);
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(reloaded.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    expect(reloaded.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a'), isNull);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-091 covers concurrent supplier-price deletions.
  test('concurrent supplier price deletions remove both independent rows', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-concurrent-delete', code: 'W10-CONCURRENT-DELETE',
      stock: 0, price: 10));
    final first = SupplierProductPrice(id: 'w10-delete-a',
      productId: 'w10-concurrent-delete', supplierId: 'w10-delete-supplier-a',
      cost: 3, currency: 'USD');
    final second = SupplierProductPrice(id: 'w10-delete-b',
      productId: 'w10-concurrent-delete', supplierId: 'w10-delete-supplier-b',
      cost: 4, currency: 'USD');
    await Future.wait(<Future<void>>[
      store.commerce.addOrUpdateSupplierProductPrice(first),
      store.commerce.addOrUpdateSupplierProductPrice(second),
    ]);
    await Future.wait(<Future<void>>[
      store.commerce.deleteSupplierProductPrice(first.id),
      store.commerce.deleteSupplierProductPrice(second.id),
    ]);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-concurrent-delete',
      supplierId: 'w10-delete-supplier-a'), isNull);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-concurrent-delete',
      supplierId: 'w10-delete-supplier-b'), isNull);
  });

  // AUD-T01C-W10-PRICE-070 covers supplier-price CSV import;
  // AUD-T01C-W10-PRICE-071 checks the saved SQLite row;
  // AUD-T01C-W10-PRICE-072 checks purchase-comparison reuse;
  // AUD-T01C-W10-PRICE-073 checks invalid-row rejection;
  // AUD-T01C-W10-PRICE-074 checks re-import idempotency;
  // AUD-T01C-W10-PRICE-075 checks reload persistence;
  // AUD-T01C-W10-PRICE-076 checks sync event recording.
  testWidgets('supplier price CSV import preserves amount metadata and reaches purchase comparison',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.commerce.addOrUpdateSupplier(Supplier(
      id: 'w10-csv-supplier', name: 'W10 CSV Supplier', phone: '',
      address: '', notes: ''));
    final priorPicker = FilePicker.platform;
    FilePicker.platform = _W10CsvPicker(
      'supplier,cost,currency,sku,min,lead,note\n'
      'W10 Unknown Supplier,1,USD,SKU-X,1,1,unknown supplier\n'
      'W10 CSV Supplier,-2,USD,SKU-N,1,1,negative cost\n'
      'W10 CSV Supplier,not-money,USD,SKU-M,1,1,malformed cost\n'
      'W10 CSV Supplier,12.5,LBP,SKU-W10,2,5,keep cool');
    addTearDown(() => FilePicker.platform = priorPicker);

    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final nameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText?.startsWith(tr.text('product_name')) == true);
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'W10 CSV Product');
    await tester.tap(find.text(tr.text('generate_barcode')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final csvButton = find.text(tr.text('csv'));
    await tester.ensureVisible(csvButton);
    await tester.tap(csvButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('csv_import_completed')), findsOneWidget);
    await tester.tap(csvButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('csv_import_completed')), findsOneWidget);
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final product = store.catalog.products
        .singleWhere((item) => item.name == 'W10 CSV Product');
    final price = store.commerce.supplierProductPriceFor(
      productId: product.id, supplierId: 'w10-csv-supplier')!;
    expect(price.cost, 12.5);
    expect(price.currency, 'LBP');
    expect(price.supplierSku, 'SKU-W10');
    expect(price.minOrderQty, 2);
    expect(price.leadTimeDays, 5);
    expect(price.notes, 'keep cool');
    final stored = await SqliteMigrationManager.database!.customSelect(
      "SELECT cost, currency, supplier_sku, min_order_qty, lead_time_days, notes "
      "FROM supplier_product_prices WHERE product_id = '${product.id}' "
      "AND supplier_id = 'w10-csv-supplier'").getSingle();
    expect(stored.data['cost'], 12.5);
    expect(stored.data['currency'], 'LBP');
    expect(stored.data['supplier_sku'], 'SKU-W10');
    expect(stored.data['min_order_qty'], 2);
    expect(stored.data['lead_time_days'], 5);
    expect(stored.data['notes'], 'keep cool');
    final syncEvents = await SqliteMigrationManager.database!.customSelect(
      "SELECT operation FROM sync_events "
      "WHERE entity_type = 'supplier_product_price' "
      "AND entity_id = '${price.id}' ORDER BY sequence").get();
    expect(syncEvents.map((row) => row.data['operation']), ['create']);
    final comparison = store.commerce.supplierPriceComparisonForProduct(product.id);
    expect(comparison, hasLength(1));
    expect(comparison.single.unitCost, 12.5);
    expect(comparison.single.currency, 'LBP');
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(reloaded.commerce.supplierPriceComparisonForProduct(product.id),
        hasLength(1));
    expect(reloaded.commerce.supplierPriceComparisonForProduct(product.id)
        .single.unitCost, 12.5);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-092 covers overlapping supplier-price CSV imports.
  testWidgets('overlapping supplier CSV imports preserve both independent rows',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.commerce.addOrUpdateSupplier(Supplier(
      id: 'w10-overlap-a', name: 'W10 Overlap A', phone: '',
      address: '', notes: ''));
    await store.commerce.addOrUpdateSupplier(Supplier(
      id: 'w10-overlap-b', name: 'W10 Overlap B', phone: '',
      address: '', notes: ''));
    final priorPicker = FilePicker.platform;
    final picker = _W10ConcurrentCsvPicker();
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = priorPicker);
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final nameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText?.startsWith(tr.text('product_name')) == true);
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'W10 Overlap Product');
    await tester.tap(find.text(tr.text('generate_barcode')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final csvButton = find.text(tr.text('csv'));
    await tester.ensureVisible(csvButton);
    await tester.tap(csvButton);
    await tester.tap(csvButton);
    expect(picker.requests, hasLength(2));
    picker.completeRequest(0,
      'supplier,cost,currency,sku\nW10 Overlap A,3,USD,SKU-A');
    picker.completeRequest(1,
      'supplier,cost,currency,sku\nW10 Overlap B,4,LBP,SKU-B');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final product = store.catalog.products
        .singleWhere((item) => item.name == 'W10 Overlap Product');
    expect(store.commerce.supplierProductPriceFor(
      productId: product.id, supplierId: 'w10-overlap-a')!.cost, 3);
    expect(store.commerce.supplierProductPriceFor(
      productId: product.id, supplierId: 'w10-overlap-b')!.cost, 4);
  });

  // AUD-T01C-W10-PRICE-002 covers denied product; AUD-T01C-W10-PRICE-012 covers override;
  // AUD-T01C-W10-PRICE-023 and AUD-T01C-W10-PRICE-024 cover supplier edit/delete;
  // AUD-T01C-W10-PRICE-036 covers bulk denial; AUD-T01C-W10-PRICE-051 covers denied override removal.
  test('product price writes reject a denied products-edit session before changing durable state', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-denied-price', code: 'W10-DENIED', stock: 0, price: 6));
    final price = store.catalog.defaultProductPriceFor('w10-denied-price')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: price.id, currencyCode: 'EUR', amount: 7);
    final supplierPrice = SupplierProductPrice(id: 'w10-denied-supplier-price',
      productId: 'w10-denied-price', supplierId: 'supplier-a', cost: 2);
    await store.commerce.addOrUpdateSupplierProductPrice(supplierPrice);
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-readonly', fullName: 'W10 readonly',
        username: 'w10-readonly', passwordHash: '', roleId: 'w10-no-role',
        extraPermissions: <String>{AppPermission.productsEdit},
        deniedPermissions: <String>{AppPermission.productsEdit}),
      currentRole: 'w10-no-role', permissions: <String>{}, rememberLogin: false);
    await expectLater(store.catalog.setDefaultProductBasePrice(
      productId: 'w10-denied-price', unitId: 'base', amount: 99,
      currencyCode: 'USD'), throwsStateError);
    await expectLater(store.catalog.setProductPriceOverride(
      productPriceId: price.id, currencyCode: 'EUR', amount: 88),
      throwsStateError);
    await expectLater(store.commerce.addOrUpdateSupplierProductPrice(
      supplierPrice.copyWith(cost: 3)), throwsStateError);
    await expectLater(store.commerce.deleteSupplierProductPrice(
      supplierPrice.id), throwsStateError);
    await expectLater(store.catalog.removeProductPriceOverride(price.id, 'EUR'),
      throwsStateError);
    await expectLater(store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-denied-price'], priceListId: 'retail',
      percentage: 10, increase: true), throwsStateError);
    expect(store.catalog.defaultProductPriceFor('w10-denied-price')!.baseAmount,
        6);
    expect(store.catalog.productPriceOverrideFor(price, 'EUR')!.isActive, isTrue);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-denied-price', supplierId: 'supplier-a')!.cost, 2);
  });

  // AUD-T01C-W10-PRICE-021 covers invalid limit; AUD-T01C-W10-PRICE-028 covers SQLite reads;
  // AUD-T01C-W10-PRICE-046 covers reload and AUD-T01C-W10-PRICE-047 covers concurrent read consistency.
  test('price history applies bounded result limits without changing history', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-history', code: 'W10-HISTORY', stock: 0, price: 7));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-history', unitId: 'base', amount: 8,
      currencyCode: 'USD');
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-history', unitId: 'base', amount: 9,
      currencyCode: 'USD');
    final all = await store.catalog.productPriceHistoryForProduct('w10-history');
    final bounded = await store.catalog.productPriceHistoryForProduct(
      'w10-history', limit: 0);
    expect(all.length, greaterThanOrEqualTo(2));
    expect(bounded, hasLength(1));
    expect(bounded.single.newAmount, 9);
    final concurrent = await Future.wait([
      store.catalog.productPriceHistoryForProduct('w10-history'),
      store.catalog.productPriceHistoryForProduct('w10-history'),
    ]);
    expect(concurrent[0].length, all.length);
    expect(concurrent[1].length, all.length);
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect((await reloaded.catalog.productPriceHistoryForProduct('w10-history'))
        .length, all.length);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-045 covers saved price mutations in the Products history view;
  // AUD-T01C-W10-PRICE-086 checks the price-history permission gate.
  testWidgets('Products history view displays persisted price edits', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-history-page', code: 'W10-HISTORY-PAGE',
      name: 'W10 History', stock: 0, price: 10));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-history-page', unitId: 'base', amount: 10,
      currencyCode: 'USD');
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-history-page', unitId: 'base', amount: 11,
      currencyCode: 'USD');

    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Price history').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('Retail: 10.0 → 11.0 USD'), findsOneWidget);
    expect(find.text('Manual change'), findsOneWidget);
  });

  testWidgets('price history action is unavailable without product view permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-history-denied', code: 'W10-HISTORY-DENIED',
      name: 'W10 Restricted History', stock: 0, price: 10));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-history-denied', unitId: 'base', amount: 11,
      currencyCode: 'USD');
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-history-reader',
        fullName: 'W10 history reader', username: 'w10-history-reader',
        passwordHash: '', roleId: 'w10-history-no-role'),
      currentRole: 'w10-history-no-role', permissions: <String>{},
      rememberLogin: false);
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byTooltip('Price history'), findsNothing);
  });

  // AUD-T01C-W10-PRICE-054 covers preview; AUD-T01C-W10-PRICE-055 empty selection;
  // AUD-T01C-W10-PRICE-056 tier read-through; AUD-T01C-W10-PRICE-057 eight-field limit;
  // AUD-T01C-W10-PRICE-061 SQLite read-through; AUD-T01C-W10-PRICE-068 replay;
  // AUD-T01C-W10-PRICE-069 reload persistence.
  testWidgets('price list preview requires a field and reads selected tier values',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-price-list-preview', code: 'W10-PRICE-LIST',
      name: 'W10 Price List', stock: 0, price: 10));
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-price-list-preview', priceListId: 'wholesale',
      amount: 7, currencyCode: 'USD');
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('price_list')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Choose up to 8 fields (0/8)'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Name'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Wholesale'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W10 Price List'), findsOneWidget);
    expect(find.textContaining('USD 7.00'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final firstPreview = find.text(tr.text('price_list'));
    await tester.tap(firstPreview);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Name')).value, isTrue);
    expect(tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Wholesale')).value, isTrue);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W10 Price List'), findsOneWidget);
    expect(find.textContaining('USD 7.00'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    await tester.pumpWidget(_saleHarness(ProductsPage(store: reloaded)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final reloadedTr = AppLocalizations.of(
      tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(reloadedTr.text('price_list')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Wholesale'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W10 Price List'), findsOneWidget);
    expect(find.textContaining('USD 7.00'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-058 covers price-list PDF artifact generation.
  test('price list PDF builder returns a document for a selected product field', () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w10-price-pdf', code: 'W10-PRICE-PDF',
      name: 'W10 Price PDF', stock: 0, price: 10);
    final bytes = await PriceListPdfService.build(
      products: <Product>[product], profile: store.runtime.profile,
      title: 'Price List - Retail', fields: const <String>['price'],
      valueResolver: (item, field) => field == 'price' ? 'USD 10.00' : '',
    );
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(8)), startsWith('%PDF-'));
  });

  // AUD-T01C-W10-PRICE-079 covers concurrent independent price-list PDF requests.
  test('concurrent price list PDF builds return separate documents for their inputs', () async {
    final store = await support.readyPhase5SqliteStore();
    final firstProduct = support.phase5Product(
      id: 'w10-pdf-concurrent-a', code: 'W10-PDF-A',
      name: 'W10 Concurrent A', stock: 0, price: 10);
    final secondProduct = support.phase5Product(
      id: 'w10-pdf-concurrent-b', code: 'W10-PDF-B',
      name: 'W10 Concurrent B', stock: 0, price: 20);
    final documents = await Future.wait(<Future<List<int>>>[
      PriceListPdfService.build(
        products: <Product>[firstProduct], profile: store.runtime.profile,
        title: 'W10 Retail A', fields: const <String>['name', 'price'],
        valueResolver: (item, field) => field == 'price' ? 'USD 10.00' : item.name),
      PriceListPdfService.build(
        products: <Product>[secondProduct], profile: store.runtime.profile,
        title: 'W10 Wholesale B', fields: const <String>['name', 'price'],
        valueResolver: (item, field) => field == 'price' ? 'USD 20.00' : item.name),
    ]);
    expect(documents, hasLength(2));
    for (final bytes in documents) {
      expect(bytes, isNotEmpty);
      expect(String.fromCharCodes(bytes.take(8)), startsWith('%PDF-'));
    }
    expect(base64Encode(documents.first), isNot(base64Encode(documents.last)));
  });

  // AUD-T01C-W10-PRICE-059 covers maximum field selection boundary.
  testWidgets('price list field selection stops at eight fields', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-price-limit', code: 'W10-PRICE-LIMIT', name: 'W10 Price Limit'));
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('price_list')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    for (var index = 0; index < 9; index++) {
      final target = find.byType(CheckboxListTile).at(index);
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }
    expect(find.text('Choose up to 8 fields (8/8)'), findsOneWidget);
    expect(find.text('Maximum 8 fields reached'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(
      find.byType(CheckboxListTile).at(8)).value, isFalse);
  });

  // AUD-T01C-W10-PRICE-060 covers price-list page permission gate.
  testWidgets('price list action is unavailable to a user without product view permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-price-list-viewer',
        fullName: 'W10 price list viewer', username: 'w10-price-list-viewer',
        passwordHash: '', roleId: 'w10-price-list-no-role'),
      currentRole: 'w10-price-list-no-role', permissions: <String>{},
      rememberLogin: false);
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    expect(find.text(tr.text('price_list')), findsNothing);
  });

  // AUD-T01C-W10-PRICE-022 covers inventory-to-catalog cost projection;
  // AUD-T01C-W10-PRICE-048 covers missing warehouse; AUD-T01C-W10-PRICE-049 concurrent reads; AUD-T01C-W10-PRICE-050 reload.
  test('cost snapshot reads inventory batch quantity and unit cost from SQLite', () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w10-cost-snapshot', code: 'W10-COST', stock: 0, cost: 7);
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(name: 'W10 Snapshot');
    final emptyWarehouse = await store.inventory.createWarehouse(
      name: 'W10 Snapshot Empty');
    await store.inventory.adjustStock(productId: product.id,
      warehouseId: warehouse.id, quantityDelta: 4, reason: 'seed W10 snapshot');
    final snapshots = await Future.wait([
      store.catalog.productCostSnapshotForProduct(product,
        warehouseId: warehouse.id),
      store.catalog.productCostSnapshotForProduct(product,
        warehouseId: emptyWarehouse.id),
    ]);
    final snapshot = snapshots[0];
    expect(snapshot.productId, product.id);
    expect(snapshot.inventoryQuantity, 4);
    expect(snapshot.currentInventoryUnitCost, closeTo(7, 0.000001));
    expect(snapshot.hasInventory, isTrue);
    expect(snapshots[1].inventoryQuantity, 0);
    expect(snapshots[1].hasInventory, isFalse);
    final unknown = await store.catalog.productCostSnapshotForProduct(
      product, warehouseId: 'w10-no-such-warehouse');
    expect(unknown.inventoryQuantity, 0);
    expect(unknown.warehouseId, 'w10-no-such-warehouse');
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    final restoredProduct = reloaded.catalog.products
        .singleWhere((item) => item.id == product.id);
    final restored = await reloaded.catalog.productCostSnapshotForProduct(
      restoredProduct, warehouseId: warehouse.id);
    expect(restored.inventoryQuantity, 4);
    expect(restored.currentInventoryUnitCost, closeTo(7, 0.000001));
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-PRICE-087 checks cost snapshot authorization.
  test('product cost snapshot requires product view permission', () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w10-cost-no-permission', code: 'W10-COST-DENIED', stock: 0, cost: 7);
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W10 Restricted Cost');
    await store.inventory.adjustStock(productId: product.id,
      warehouseId: warehouse.id, quantityDelta: 2, reason: 'seed restricted cost');
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-cost-reader',
        fullName: 'W10 cost reader', username: 'w10-cost-reader',
        passwordHash: '', roleId: 'w10-cost-no-role'),
      currentRole: 'w10-cost-no-role', permissions: <String>{},
      rememberLogin: false);
    await expectLater(store.catalog.productCostSnapshotForProduct(
      product, warehouseId: warehouse.id), throwsStateError);
  });

  // AUD-T01C-W10-PRICE-052 covers missing-product boundaries; AUD-T01C-W10-PRICE-053 covers
  // read-permission boundaries.
  test('supplier purchase price comparison is scoped to product and requires view permission', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-purchase-comparison', code: 'W10-PURCHASE-COMPARE',
      stock: 0, price: 10));
    await store.commerce.createPurchase(
      supplierId: 'w10-supplier-a', supplierName: 'W10 Supplier A',
      paymentMethod: 'Credit', paymentStatus: 'credit',
      items: const [PurchaseItem(productId: 'w10-purchase-comparison',
        productName: 'W10 Purchase Compare', quantity: 2, unitCost: 8)]);
    await store.commerce.createPurchase(
      supplierId: 'w10-supplier-b', supplierName: 'W10 Supplier B',
      paymentMethod: 'Credit', paymentStatus: 'credit',
      items: const [PurchaseItem(productId: 'w10-purchase-comparison',
        productName: 'W10 Purchase Compare', quantity: 4, unitCost: 3)]);

    expect(store.commerce.purchasePriceHistoryForProduct('w10-missing-product'),
        isEmpty);
    expect(store.commerce.supplierPriceComparisonForProduct(
      'w10-purchase-comparison').map((item) => item.unitCost), [3, 8]);
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-purchase-viewer',
        fullName: 'W10 purchase viewer', username: 'w10-purchase-viewer',
        passwordHash: '', roleId: 'w10-purchase-no-role'),
      currentRole: 'w10-purchase-no-role', permissions: <String>{},
      rememberLogin: false);
    expect(() => store.commerce.purchasePriceHistoryForProduct(
      'w10-purchase-comparison'), throwsStateError);
  });

  // AUD-T01C-W10-PRICE-009 covers independent arithmetic; AUD-T01C-W10-PRICE-010 covers SQLite state.
  test('bulk adjustment arithmetic updates retail product fields and leaves wholesale untouched', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-bulk-retail', code: 'W10-BULK-R', stock: 2, price: 100));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-bulk-wholesale', code: 'W10-BULK-W', stock: 2, price: 100));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-bulk-retail', unitId: 'base', amount: 100,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-bulk-retail', priceListId: 'wholesale', amount: 75,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-bulk-wholesale', priceListId: 'wholesale', amount: 40,
      currencyCode: 'USD');

    final retailResult = await store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-bulk-retail'], priceListId: 'retail',
      percentage: 10, increase: true);
    final wholesaleResult = await store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-bulk-wholesale'], priceListId: 'wholesale',
      percentage: 25, increase: false);

    expect(retailResult.updatedCount, 1);
    expect(wholesaleResult.updatedCount, 1);
    expect(store.catalog.productPriceFor('w10-bulk-retail', 'retail')!.baseAmount,
        110);
    expect(store.catalog.productPriceFor('w10-bulk-retail', 'wholesale')!.baseAmount,
        75);
    expect(store.catalog.products.singleWhere((item) =>
        item.id == 'w10-bulk-retail').originalPrice, 110);
    expect(store.catalog.productPriceFor('w10-bulk-wholesale', 'wholesale')!
        .baseAmount, 30);
    expect(store.catalog.products.singleWhere((item) =>
        item.id == 'w10-bulk-wholesale').originalPrice, 100);
    final persistedBulk = await SqliteMigrationManager.database!.customSelect(
      "SELECT base_amount FROM product_prices "
      "WHERE product_id = 'w10-bulk-wholesale' AND price_list_id = 'wholesale' "
      "AND unit_id = 'base'").getSingle();
    expect(persistedBulk.data['base_amount'], 30);
    final retailHistory = await store.catalog.productPriceHistoryForProduct(
      'w10-bulk-retail');
    expect(retailHistory.any((entry) => entry.batchId == retailResult.batchId &&
      entry.oldAmount == 100 && entry.newAmount == 110), isTrue);
  });

  // AUD-T01C-W10-PRICE-078 covers all-or-nothing behavior for overflowing bulk adjustments.
  test('overflowing bulk price adjustment leaves all targeted prices unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-bulk-overflow', code: 'W10-BULK-OVERFLOW', stock: 0,
      price: 1000));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-bulk-overflow', unitId: 'base', amount: 1000,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-bulk-overflow', priceListId: 'wholesale', amount: 700,
      currencyCode: 'USD');
    final beforeHistory = await store.catalog.productPriceHistoryForProduct(
      'w10-bulk-overflow');
    await expectLater(store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-bulk-overflow'], priceListId: 'retail',
      percentage: double.maxFinite, increase: true), throwsArgumentError);
    expect(store.catalog.productPriceFor('w10-bulk-overflow', 'retail')!
        .baseAmount, 1000);
    expect(store.catalog.productPriceFor('w10-bulk-overflow', 'wholesale')!
        .baseAmount, 700);
    expect(await store.catalog.productPriceHistoryForProduct(
      'w10-bulk-overflow'), beforeHistory);
    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT price_list_id, base_amount FROM product_prices "
      "WHERE product_id = 'w10-bulk-overflow'").get();
    expect(rows.length, 2);
    expect(rows.singleWhere((row) => row.data['price_list_id'] == 'retail')
        .data['base_amount'], 1000);
    expect(rows.singleWhere((row) => row.data['price_list_id'] == 'wholesale')
        .data['base_amount'], 700);
  });

  // AUD-T01C-W10-PRICE-039 checks simultaneous distinct bulk targets.
  test('concurrent bulk price adjustments retain independent product outcomes', () async {
    final store = await support.readyPhase5SqliteStore();
    for (final item in <(String, double)>[
      ('w10-bulk-concurrent-a', 10), ('w10-bulk-concurrent-b', 20),
    ]) {
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: item.$1, code: item.$1, stock: 0, price: item.$2));
      await store.catalog.setDefaultProductBasePrice(productId: item.$1,
        unitId: 'base', amount: item.$2, currencyCode: 'USD');
    }
    await Future.wait([
      store.catalog.bulkAdjustProductPrices(
        productIds: const ['w10-bulk-concurrent-a'], priceListId: 'retail',
        percentage: 10, increase: true),
      store.catalog.bulkAdjustProductPrices(
        productIds: const ['w10-bulk-concurrent-b'], priceListId: 'retail',
        percentage: 25, increase: false),
    ]);
    expect(store.catalog.productPriceFor('w10-bulk-concurrent-a', 'retail')!
        .baseAmount, 11);
    expect(store.catalog.productPriceFor('w10-bulk-concurrent-b', 'retail')!
        .baseAmount, 15);
  });

  // AUD-T01C-W10-PRICE-007 covers concurrent list writes; AUD-T01C-W10-PRICE-017 covers unit writes;
  // AUD-T01C-W10-PRICE-008, AUD-T01C-W10-PRICE-018, and AUD-T01C-W10-PRICE-040 cover fresh-store list, unit, and bulk persistence.
  test('concurrent disjoint tier writes survive a fresh AppStore reload', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-reload', code: 'W10-RELOAD', stock: 0, price: 20));
    await Future.wait(<Future<void>>[
      store.catalog.setDefaultProductBasePrice(productId: 'w10-reload',
        unitId: 'case', amount: 120, currencyCode: 'USD'),
      store.catalog.setProductBasePriceForList(productId: 'w10-reload',
        priceListId: 'retail', amount: 20, currencyCode: 'USD'),
      store.catalog.setProductBasePriceForList(productId: 'w10-reload',
        priceListId: 'wholesale', amount: 15, currencyCode: 'USD'),
      store.catalog.setProductBasePriceForList(productId: 'w10-reload',
        priceListId: 'wholesale_bulk', amount: 12, currencyCode: 'USD'),
    ]);
    await store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-reload'], priceListId: 'wholesale_bulk',
      percentage: 10, increase: true);

    final restarted = AppStore();
    await restarted.runtime.initialize();
    expect(restarted.catalog.productPriceFor('w10-reload', 'retail')!.baseAmount,
        20);
    expect(restarted.catalog.productPriceFor('w10-reload', 'wholesale')!.baseAmount,
        15);
    expect(restarted.catalog.productPriceFor('w10-reload', 'wholesale_bulk')!
        .baseAmount, 13.2);
    expect(restarted.catalog.productPriceFor('w10-reload', 'retail',
        unitId: 'case')!.baseAmount, 120);
    await restarted.runtime.prepareForShutdown();
    restarted.dispose();
  });

  // AUD-T01C-W10-PRICE-005 links catalog bulk changes to sales; AUD-T01C-W10-PRICE-011 covers cart value.
  testWidgets('bulk-adjusted retail tier appears in the sales cart', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-bulk-sale', code: 'W10-BULK-SALE', name: 'W10 Bulk Sale',
      stock: 8, price: 100, cost: 40));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-bulk-sale', unitId: 'base', amount: 100,
      currencyCode: 'USD');
    await store.catalog.bulkAdjustProductPrices(
      productIds: const ['w10-bulk-sale'], priceListId: 'retail',
      percentage: 10, increase: true);

    await tester.pumpWidget(_saleHarness(SalesPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(ChoiceChip, tr.text('retail_price')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('W10 Bulk Sale').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final displayAmount = formatUsdReferenceAmount(110, store.runtime.profile);
    expect(find.textContaining('W10-BULK-SALE • $displayAmount'), findsOneWidget);
  });

  // AUD-T01C-W10-PRICE-019 links override activation to sales; AUD-T01C-W10-PRICE-020 covers removal.
  testWidgets('sale reads an active currency override and returns to base price when it is removed',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-override-sale', code: 'W10-OVERRIDE-SALE',
      name: 'W10 Override Sale', stock: 5, price: 10, cost: 4));
    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-override-sale', unitId: 'base', amount: 10,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-override-sale', priceListId: 'wholesale', amount: 8,
      currencyCode: 'USD');
    final retail = store.catalog.defaultProductPriceFor('w10-override-sale')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: retail.id, currencyCode: 'USD', amount: 20);

    await tester.pumpWidget(_saleHarness(SalesPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(find.widgetWithText(ChoiceChip, tr.text('retail_price')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('W10 Override Sale').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W10-OVERRIDE-SALE • '
        '${formatUsdReferenceAmount(20, store.runtime.profile)}'), findsOneWidget);

    await store.catalog.removeProductPriceOverride(retail.id, 'USD');
    await tester.tap(find.widgetWithText(ChoiceChip, tr.text('wholesale_price')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(ChoiceChip, tr.text('retail_price')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('W10-OVERRIDE-SALE • '
        '${formatUsdReferenceAmount(10, store.runtime.profile)}'), findsOneWidget);
  });

  // AUD-T01C-W10-PRICE-062 covers quick-grid write;
  // AUD-T01C-W10-PRICE-063 covers physical persistence;
  // AUD-T01C-W10-PRICE-064 covers sale reuse;
  // AUD-T01C-W10-PRICE-065 covers short-name boundary;
  // AUD-T01C-W10-PRICE-066 covers repeated assignment idempotency;
  // AUD-T01C-W10-PRICE-067 covers reload persistence.
  testWidgets('adding a product to quick products stores it for the sales grid',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final nameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText?.startsWith(tr.text('product_name')) == true);
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'W10 Quick Product');
    await tester.tap(find.text(tr.text('generate_barcode')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final quickToggle = find.widgetWithText(
      SwitchListTile, tr.text('add_to_quick_products'));
    await tester.ensureVisible(quickToggle);
    await tester.tap(quickToggle);
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final product = store.catalog.products
        .singleWhere((item) => item.name == 'W10 Quick Product');
    final rawPages = LocalDatabaseService.getString('sale_quick_product_pages_v1');
    final pages = jsonDecode(rawPages!) as List<dynamic>;
    final slots = (pages.single as Map<String, dynamic>)['slots'] as List<dynamic>;
    expect((slots.first as Map<String, dynamic>)['productId'], product.id);
    expect((slots.first as Map<String, dynamic>)['shortName'], 'W10 Quick Prod');

    final originalStoredPages = rawPages;
    await tester.tap(find.byTooltip(tr.text('edit')).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final editQuickToggle = find.widgetWithText(
      SwitchListTile, tr.text('add_to_quick_products'));
    await tester.ensureVisible(editQuickToggle);
    await tester.tap(editQuickToggle);
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final repeatedPages = jsonDecode(
      LocalDatabaseService.getString('sale_quick_product_pages_v1')!) as List<dynamic>;
    final repeatedSlots = (repeatedPages.single as Map<String, dynamic>)['slots']
        as List<dynamic>;
    expect(repeatedSlots.where((slot) =>
        (slot as Map<String, dynamic>)['productId'] == product.id), hasLength(1));

    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(LocalDatabaseService.getString('sale_quick_product_pages_v1'),
        originalStoredPages);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();

    await tester.pumpWidget(_saleHarness(SalesPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('W10 Quick Product'), findsWidgets);
  });

  // AUD-T01C-W10-PRICE-080 covers recovery when quick-grid storage is malformed.
  testWidgets('quick product assignment recovers from malformed saved grid data',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await LocalDatabaseService.setString(
      'sale_quick_product_pages_v1', '{malformed json');
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final nameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText?.startsWith(tr.text('product_name')) == true);
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'W10 Recovered Quick Product');
    await tester.tap(find.text(tr.text('generate_barcode')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final quickToggle = find.widgetWithText(
      SwitchListTile, tr.text('add_to_quick_products'));
    await tester.ensureVisible(quickToggle);
    await tester.tap(quickToggle);
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final product = store.catalog.products
        .singleWhere((item) => item.name == 'W10 Recovered Quick Product');
    final recovered = jsonDecode(LocalDatabaseService.getString(
      'sale_quick_product_pages_v1')!) as List<dynamic>;
    final slots = (recovered.single as Map<String, dynamic>)['slots'] as List<dynamic>;
    expect((slots.first as Map<String, dynamic>)['productId'], product.id);
    expect(slots.where((slot) =>
        (slot as Map<String, dynamic>)['productId'] == product.id), hasLength(1));
  });

  // AUD-T01C-W10-PRICE-084 checks quick-grid management authorization;
  // AUD-T01C-W10-PRICE-085 checks supplier CSV import authorization.
  testWidgets('product editor actions are unavailable without product management permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-no-edit-permission', code: 'W10-NO-EDIT',
      name: 'W10 Restricted Product', stock: 0, price: 5));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-no-product-management',
        fullName: 'W10 read only', username: 'w10-read-only',
        passwordHash: '', roleId: 'w10-no-product-management-role'),
      currentRole: 'w10-no-product-management-role', permissions: <String>{},
      rememberLogin: false);
    await tester.pumpWidget(_saleHarness(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    final add = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('add_product')));
    expect(add.onPressed, isNull);
    final edit = tester.widget<IconButton>(
      find.byTooltip(tr.text('edit')).first);
    expect(edit.onPressed, isNull);
  });
}
