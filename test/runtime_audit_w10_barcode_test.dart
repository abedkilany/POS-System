import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/barcode_label_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/barcode/barcode_labels_page.dart';
import 'package:ventio/features/barcode/barcode_scanner_page.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _W10ScannerPlatform extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast();

  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;

  @override
  Stream<TorchState> get torchStateStream => Stream<TorchState>.value(TorchState.off);

  @override
  Stream<double> get zoomScaleStateStream => Stream<double>.value(1);

  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.off,
        size: Size(640, 480),
        numberOfCameras: 1,
      );

  @override
  Future<void> stop() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> toggleTorch() async {}

  @override
  Future<void> dispose() async {
    await captures.close();
  }
}

Widget _localized(Widget child) => MaterialApp(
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

  // AUD-T01C-W10-BARCODE-001 covers eligible rows; AUD-T01C-W10-BARCODE-002
  // covers deleted rows; AUD-T01C-W10-BARCODE-004
  // independently checks the EAN-13 check digit; AUD-T01C-W10-BARCODE-005 checks SQLite.
  // AUD-T01C-W10-BARCODE-029 covers replay; AUD-T01C-W10-BARCODE-030 covers reload;
  // AUD-T01C-W10-BARCODE-032 covers sales lookup; AUD-T01C-W10-BARCODE-034 checks sync.
  testWidgets('confirmed missing-barcode generation changes only eligible products and stores a valid check digit',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-barcode-existing', code: 'W10-BAR-A', stock: 0, price: 3)
      .copyWith(barcode: '1234567890128'));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-barcode-missing', code: 'W10-BAR-B', stock: 0, price: 4));
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-barcode-deleted', code: 'W10-BAR-D', stock: 0, price: 5)
      .copyWith(deletedAt: DateTime.utc(2025)));

    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)));
    await tester.tap(find.text(tr.text('generate_missing_barcodes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('confirm')));
    await tester.pumpAndSettle();

    final generated = store.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-missing').barcode;
    expect(generated, matches(RegExp(r'^\d{13}$')));
    var weightedBodySum = 0;
    for (var index = 0; index < 12; index++) {
      weightedBodySum += int.parse(generated[index]) * (index.isEven ? 1 : 3);
    }
    expect(int.parse(generated[12]), (10 - weightedBodySum % 10) % 10);
    expect(store.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-existing').barcode,
        '1234567890128');
    expect(store.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-deleted').barcode, '');
    final stored = await SqliteMigrationManager.database!.customSelect(
      "SELECT barcode FROM products WHERE id = 'w10-barcode-missing'").getSingle();
    expect(stored.data['barcode'], generated);
    expect(store.sync.changes.any((change) =>
      change.entityType == 'product' &&
      change.entityId == 'w10-barcode-missing' &&
      change.operation == 'update'), isTrue);
    final saleMatch = await LocalDatabaseService
        .findSaleBarcodeProductFromSqlite(generated);
    expect((saleMatch!['product'] as Map<String, dynamic>)['id'],
        'w10-barcode-missing');
    await tester.tap(find.text(tr.text('generate_missing_barcodes')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(tr.text('confirm')));
    await tester.pumpAndSettle();
    expect(store.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-missing').barcode,
      generated);
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(reloaded.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-missing').barcode,
      generated);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-BARCODE-003 covers the denied-session control.
  testWidgets('barcode generation control is disabled without product management permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-barcode-denied', code: 'W10-BAR-DENIED', stock: 0));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-barcode-viewer',
        fullName: 'W10 barcode viewer', username: 'w10-barcode-viewer',
        passwordHash: '', roleId: 'w10-barcode-no-role'),
      currentRole: 'w10-barcode-no-role', permissions: <String>{},
      rememberLogin: false);

    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: store)));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)));
    final generate = tester.widget<OutlinedButton>(
      find.widgetWithText(
          OutlinedButton, tr.text('generate_missing_barcodes')));
    expect(generate.onPressed, isNull);
    expect(store.catalog.products
        .singleWhere((item) => item.id == 'w10-barcode-denied').barcode, '');
  });

  // AUD-T01C-W10-BARCODE-006 covers editor generation; AUD-T01C-W10-BARCODE-007 covers
  // check-digit math; AUD-T01C-W10-BARCODE-008 covers saved product storage;
  // AUD-T01C-W10-BARCODE-024 covers used-barcode avoidance;
  // AUD-T01C-W10-BARCODE-025 covers barcode retention after reload.
  testWidgets('product editor generates and saves a unique valid barcode',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-editor-existing', code: 'W10-EDITOR-EXISTING')
      .copyWith(barcode: '1234567890128'));

    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('generate_barcode')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final nameField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText?.startsWith(tr.text('product_name')) == true);
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'W10 Editor Generated');
    await tester.ensureVisible(find.text(tr.text('save')));
    await tester.tap(find.text(tr.text('save')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final generatedProduct = store.catalog.products
        .singleWhere((item) => item.name == 'W10 Editor Generated');
    final generated = generatedProduct.barcode;
    expect(generated, matches(RegExp(r'^\d{13}$')));
    expect(generated, isNot('1234567890128'));
    var weightedBodySum = 0;
    for (var index = 0; index < 12; index++) {
      weightedBodySum += int.parse(generated[index]) * (index.isEven ? 1 : 3);
    }
    expect(int.parse(generated[12]), (10 - weightedBodySum % 10) % 10);
    final stored = await SqliteMigrationManager.database!.customSelect(
      "SELECT barcode FROM products WHERE id = '${generatedProduct.id}'")
      .getSingle();
    expect(stored.data['barcode'], generated);
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    expect(reloaded.catalog.products
        .singleWhere((item) => item.id == generatedProduct.id).barcode,
      generated);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-BARCODE-009 covers denied product-editor access;
  // AUD-T01C-W10-BARCODE-018 covers denied barcode-copy access through the editor;
  // AUD-T01C-W10-BARCODE-033 covers denied scanner access through the editor.
  testWidgets('product editor entry is disabled without product management permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-product-viewer',
        fullName: 'W10 product viewer', username: 'w10-product-viewer',
        passwordHash: '', roleId: 'w10-product-no-role'),
      currentRole: 'w10-product-no-role', permissions: <String>{},
      rememberLogin: false);
    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    final add = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, tr.text('add_product')));
    expect(add.onPressed, isNull);
  });

  // AUD-T01C-W10-BARCODE-010 covers selected label rows;
  // AUD-T01C-W10-BARCODE-011 covers the upper quantity bound;
  // AUD-T01C-W10-BARCODE-012 covers zero-quantity deselection.
  testWidgets('barcode label selection enables printing and clamps quantity to 999',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-label-select', code: 'W10-LABEL', name: 'W10 Label Product',
      stock: 0, price: 5).copyWith(barcode: '5555555555550'));
    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.textContaining('${tr.text('print_barcodes')} (1)'), findsOneWidget);
    final quantity = find.byType(TextFormField).first;
    await tester.enterText(quantity, '1000');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<TextFormField>(quantity).controller!.text, '999');
    expect(find.textContaining('${tr.text('print_barcodes')} (1)'), findsOneWidget);
    await tester.enterText(quantity, '1');
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.remove_circle_outline).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
    expect(find.textContaining('${tr.text('print_barcodes')} (0)'), findsOneWidget);
  });

  // AUD-T01C-W10-BARCODE-013 covers invalid label-date rejection;
  // AUD-T01C-W10-BARCODE-021 checks rejected settings are not persisted.
  testWidgets('barcode print settings reject a missing required date',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('barcode_label_production_date'), isNull);
    expect(prefs.getString('barcode_label_expiry_date'), isNull);
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-label-invalid-date', code: 'W10-LABEL-DATE',
      name: 'W10 Label Date', stock: 0, price: 5)
      .copyWith(barcode: '5555555555550'));
    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('${tr.text('print_barcodes')} (1)'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('print')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('barcode_invalid_date')), findsOneWidget);
    expect(find.text(tr.text('barcode_print_settings')), findsOneWidget);
    expect(prefs.getString('barcode_label_production_date'), isNull);
    expect(prefs.getString('barcode_label_expiry_date'), isNull);
  });

  // AUD-T01C-W10-BARCODE-014 covers saved print-option reads;
  // AUD-T01C-W10-BARCODE-020 covers settings across store reload.
  testWidgets('barcode print settings load saved dates and price option after store reload',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('barcode_label_production_date', '2025-01-02');
    await prefs.setString('barcode_label_expiry_date', '2025-12-31');
    await prefs.setBool('barcode_label_show_price', true);
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-label-saved-options', code: 'W10-LABEL-SAVED',
      name: 'W10 Saved Options', stock: 0, price: 5)
      .copyWith(barcode: '5555555555550'));
    final reloaded = AppStore();
    await reloaded.runtime.initialize();
    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: reloaded)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(
        tester.element(find.byType(BarcodeLabelsPage)));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('${tr.text('print_barcodes')} (1)'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final production = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == tr.text('barcode_production_date'));
    final expiry = find.byWidgetPredicate((widget) =>
        widget is TextField &&
        widget.decoration?.labelText == tr.text('barcode_expiry_date'));
    expect(tester.widget<TextField>(production).controller!.text, '2025-01-02');
    expect(tester.widget<TextField>(expiry).controller!.text, '2025-12-31');
    expect(tester.widget<SwitchListTile>(find.widgetWithText(
      SwitchListTile, tr.text('barcode_show_price'))).value, isTrue);
    await reloaded.runtime.prepareForShutdown();
    reloaded.dispose();
  });

  // AUD-T01C-W10-BARCODE-015 covers trimmed clipboard copy and success feedback;
  // AUD-T01C-W10-BARCODE-031 covers the clipboard platform write.
  testWidgets('copy product barcode trims the value and reports success',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-copy-barcode', code: 'W10-COPY', name: 'W10 Copy Barcode',
      stock: 0, price: 5).copyWith(barcode: '  5555555555550  '));
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
      SystemChannels.platform, null));
    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.byTooltip(tr.text('edit')).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('copy_barcode')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(copied, ['5555555555550']);
    expect(find.text(tr.text('barcode_copied')), findsOneWidget);
  });

  // AUD-T01C-W10-BARCODE-016 covers blank clipboard-source rejection.
  testWidgets('copy product barcode ignores a blank barcode', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-copy-empty-barcode', code: 'W10-COPY-EMPTY',
      name: 'W10 Empty Barcode', stock: 0, price: 5)
      .copyWith(barcode: '   '));
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add('called');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
      SystemChannels.platform, null));
    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.byTooltip(tr.text('edit')).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('copy_barcode')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(copied, isEmpty);
    expect(find.text(tr.text('barcode_copied')), findsNothing);
  });

  // AUD-T01C-W10-BARCODE-017 covers scanner behavior on unsupported platforms.
  testWidgets('product barcode scanner explains unsupported platform use',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);
    final store = await support.readyPhase5SqliteStore();
    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('scan_with_camera')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('camera_scanner_not_supported')), findsOneWidget);
    expect(find.text(tr.text('camera_scanner_not_supported_desc')), findsOneWidget);
  });

  // AUD-T01C-W10-BARCODE-019 covers concurrent label PDF requests.
  test('concurrent barcode label builds return independent documents', () async {
    final store = await support.readyPhase5SqliteStore();
    final firstProduct = support.phase5Product(
      id: 'w10-label-pdf-a', code: 'W10-LABEL-PDF-A',
      name: 'W10 Label PDF A', stock: 0, price: 10)
      .copyWith(barcode: '5555555555550');
    final secondProduct = support.phase5Product(
      id: 'w10-label-pdf-b', code: 'W10-LABEL-PDF-B',
      name: 'W10 Label PDF B', stock: 0, price: 20)
      .copyWith(barcode: '4006381333931');
    final documents = await Future.wait(<Future<List<int>>>[
      BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[
          BarcodeLabelItem(product: firstProduct, quantity: 1,
            price: 10, priceCurrency: 'USD')],
        profile: store.runtime.profile,
        options: const BarcodeLabelPrintOptions(showPrice: true)),
      BarcodeLabelPdfService.buildPdf(
        items: <BarcodeLabelItem>[
          BarcodeLabelItem(product: secondProduct, quantity: 2,
            price: 20, priceCurrency: 'LBP')],
        profile: store.runtime.profile,
        options: const BarcodeLabelPrintOptions(showPrice: true)),
    ]);
    expect(documents, hasLength(2));
    for (final bytes in documents) {
      expect(bytes, isNotEmpty);
      expect(String.fromCharCodes(bytes.take(8)), startsWith('%PDF-'));
    }
    expect(documents.first.length, isNot(documents.last.length));
  });

  // AUD-T01C-W10-BARCODE-022 covers print-option propagation into the PDF.
  test('show-price label setting changes the generated barcode PDF', () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w10-label-price-option', code: 'W10-LABEL-PRICE',
      name: 'W10 Label Price', stock: 0, price: 10)
      .copyWith(barcode: '5555555555550');
    final item = BarcodeLabelItem(
      product: product, quantity: 1, price: 10, priceCurrency: 'USD');
    final hiddenPrice = await BarcodeLabelPdfService.buildPdf(
      items: <BarcodeLabelItem>[item], profile: store.runtime.profile,
      options: const BarcodeLabelPrintOptions(showPrice: false));
    final shownPrice = await BarcodeLabelPdfService.buildPdf(
      items: <BarcodeLabelItem>[item], profile: store.runtime.profile,
      options: const BarcodeLabelPrintOptions(showPrice: true));
    expect(hiddenPrice, isNotEmpty);
    expect(shownPrice, isNotEmpty);
    expect(String.fromCharCodes(hiddenPrice.take(8)), startsWith('%PDF-'));
    expect(String.fromCharCodes(shownPrice.take(8)), startsWith('%PDF-'));
    expect(hiddenPrice.length, isNot(shownPrice.length));
  });

  // AUD-T01C-W10-BARCODE-023 covers copy-count expansion in the output.
  test('barcode PDF output expands for each requested label copy', () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'w10-label-copy-count', code: 'W10-LABEL-COPIES',
      name: 'W10 Label Copies', stock: 0, price: 5)
      .copyWith(barcode: '5555555555550');
    final single = await BarcodeLabelPdfService.buildPdf(
      items: <BarcodeLabelItem>[
        BarcodeLabelItem(product: product, quantity: 1)],
      profile: store.runtime.profile);
    final triple = await BarcodeLabelPdfService.buildPdf(
      items: <BarcodeLabelItem>[
        BarcodeLabelItem(product: product, quantity: 3)],
      profile: store.runtime.profile);
    expect(String.fromCharCodes(single.take(8)), startsWith('%PDF-'));
    expect(String.fromCharCodes(triple.take(8)), startsWith('%PDF-'));
    expect(triple.length, greaterThan(single.length));
  });

  // AUD-T01C-W10-BARCODE-028 checks barcode-label printing authorization.
  testWidgets('barcode label printing is disabled without product view permission',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-label-no-view', code: 'W10-LABEL-NO-VIEW',
      name: 'W10 Restricted Label', stock: 0, price: 5)
      .copyWith(barcode: '5555555555550'));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-label-reader',
        fullName: 'W10 label reader', username: 'w10-label-reader',
        passwordHash: '', roleId: 'w10-label-no-role'),
      currentRole: 'w10-label-no-role', permissions: <String>{},
      rememberLogin: false);
    await tester.pumpWidget(_localized(BarcodeLabelsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(
      tester.element(find.byType(BarcodeLabelsPage)));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final printButton = tester.widget<FilledButton>(find.widgetWithText(
      FilledButton, '${tr.text('print_barcodes')} (1)'));
    expect(printButton.onPressed, isNull);
  });

  // AUD-T01C-W10-BARCODE-026 covers trimmed output, empty-value filtering and one-shot handling.
  testWidgets('barcode scanner returns the first trimmed nonempty detection once',
      (tester) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);
    final previousScannerPlatform = MobileScannerPlatform.instance;
    final scannerPlatform = _W10ScannerPlatform();
    MobileScannerPlatform.instance = scannerPlatform;
    addTearDown(() {
      MobileScannerPlatform.instance = previousScannerPlatform;
      MobileScannerController.resetPlatformSessionOwner();
    });
    await support.readyPhase5SqliteStore();
    await LocalDatabaseService.setString(
      'barcode_feedback_sound_enabled_v1', 'false');
    await LocalDatabaseService.setString(
      'barcode_feedback_vibration_enabled_v1', 'false');
    String? scanned;
    var completedScans = 0;
    await tester.pumpWidget(_localized(Builder(builder: (context) =>
      TextButton(
        onPressed: () {
          Navigator.of(context).push<String>(MaterialPageRoute(
            builder: (_) => const BarcodeScannerPage())).then((value) {
              scanned = value;
              completedScans += 1;
            });
        },
        child: const Text('Open scanner'),
      ))));
    await tester.tap(find.text('Open scanner'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    scannerPlatform.captures.add(const BarcodeCapture(barcodes: <Barcode>[
      Barcode(rawValue: '   '),
      Barcode(rawValue: '  W10-SCANNED  '),
      Barcode(rawValue: 'W10-LATER'),
    ]));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(scanned, 'W10-SCANNED');
    expect(completedScans, 1);
  });

  // AUD-T01C-W10-BARCODE-027 covers scanner-to-product-editor integration.
  testWidgets('scanned barcode populates the product editor field',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);
    final previousScannerPlatform = MobileScannerPlatform.instance;
    final scannerPlatform = _W10ScannerPlatform();
    MobileScannerPlatform.instance = scannerPlatform;
    addTearDown(() {
      MobileScannerPlatform.instance = previousScannerPlatform;
      MobileScannerController.resetPlatformSessionOwner();
    });
    final store = await support.readyPhase5SqliteStore();
    await LocalDatabaseService.setString(
      'barcode_feedback_sound_enabled_v1', 'false');
    await LocalDatabaseService.setString(
      'barcode_feedback_vibration_enabled_v1', 'false');
    await tester.pumpWidget(_localized(ProductsPage(store: store)));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
    await tester.tap(find.text(tr.text('add_product')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip(tr.text('scan_with_camera')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    scannerPlatform.captures.add(const BarcodeCapture(barcodes: <Barcode>[
      Barcode(rawValue: '  W10-EDITOR-SCAN  '),
    ]));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final barcodeField = find.byWidgetPredicate((widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText == tr.text('barcode'));
    expect(tester.widget<TextFormField>(barcodeField).controller!.text,
        'W10-EDITOR-SCAN');
  });
}
