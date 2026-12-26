import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _localizedProductsPage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ProductsPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-BAR-001-X-01 scanned barcode reaches saved catalog product',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previousPlatform = MobileScannerPlatform.instance;
      final scannerPlatform = _FakeScannerPlatform();
      MobileScannerPlatform.instance = scannerPlatform;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        debugDefaultTargetPlatformOverride = null;
        MobileScannerPlatform.instance = previousPlatform;
        await scannerPlatform.dispose();
      });

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-barcode-catalog-creator',
          fullName: 'Barcode catalog creator',
          username: 'm02-w1-barcode-catalog-creator',
          passwordHash: '',
          roleId: 'm02-w1-barcode-catalog-creator-role',
        ),
        currentRole: 'Barcode catalog creator',
        permissions: const <String>{AppPermission.productsCreate},
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedProductsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.text(tr.text('add_product')));
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText
                    ?.startsWith(tr.text('product_name')) ==
                true,
      );
      await tester.ensureVisible(nameField);
      await tester.enterText(nameField, 'M02 scanned catalog product');
      final scanButton = find.byWidgetPredicate(
        (widget) => widget is IconButton &&
            widget.tooltip == tr.text('scan_with_camera'),
      );
      await tester.ensureVisible(scanButton);
      await tester.tap(scanButton);
      await tester.pumpAndSettle();

      scannerPlatform.addCapture(const BarcodeCapture(
        barcodes: <Barcode>[
          Barcode(rawValue: null),
          Barcode(rawValue: '  0012345678905  '),
        ],
      ));
      await tester.pumpAndSettle();
      final barcodeField = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('barcode'),
      );
      expect(tester.widget<TextFormField>(barcodeField).controller?.text,
          '0012345678905');

      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final savedProduct = store.catalog.products.singleWhere(
        (item) => item.name == 'M02 scanned catalog product',
      );
      expect(savedProduct.barcode, '0012345678905');
      final durableProduct = (await BusinessSqliteStore.readProducts(
        SqliteMigrationManager.database!,
      )).singleWhere((item) => item.id == savedProduct.id);
      expect(durableProduct.barcode, '0012345678905');
    },
  );
}

class _FakeScannerPlatform extends MobileScannerPlatform {
  final StreamController<BarcodeCapture> _captures =
      StreamController<BarcodeCapture>.broadcast();

  @override
  Stream<BarcodeCapture?> get barcodesStream => _captures.stream;

  @override
  Stream<TorchState> get torchStateStream =>
      Stream<TorchState>.value(TorchState.unavailable);

  @override
  Stream<double> get zoomScaleStateStream => Stream<double>.value(1);

  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.unavailable,
        size: Size(200, 200),
        numberOfCameras: 1,
      );

  @override
  Widget buildCameraView() => const SizedBox.square(dimension: 100);

  void addCapture(BarcodeCapture capture) => _captures.add(capture);

  @override
  Future<void> dispose() => _captures.isClosed
      ? Future<void>.value()
      : _captures.close();
}
