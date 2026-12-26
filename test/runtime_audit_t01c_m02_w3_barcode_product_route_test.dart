import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _productsApp(AppStore store) => MaterialApp(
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

Future<void> _setProductSession(
  AppStore store, {
  required Set<String> permissions,
  required String userId,
}) async {
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: userId,
      fullName: userId,
      username: userId,
      passwordHash: '',
      roleId: userId,
    ),
    currentRole: userId,
    permissions: permissions,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-BAR-001-X-02 product editor receives the barcode scanner result',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final previousPlatform = MobileScannerPlatform.instance;
      final fakePlatform = _FakeMobileScannerPlatform();
      MobileScannerPlatform.instance = fakePlatform;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        MobileScannerPlatform.instance = previousPlatform;
        await fakePlatform.dispose();
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final store = await support.readyPhase5SqliteStore();
      await _setProductSession(
        store,
        userId: 'm02-w3-barcode-editor',
        permissions: <String>{
          AppPermission.productsView,
          AppPermission.productsCreate,
          AppPermission.productsEdit,
        },
      );
      await tester.pumpWidget(_productsApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.text(tr.text('add_product')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('scan_with_camera')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      fakePlatform.addBarcode(
        const BarcodeCapture(
          barcodes: <Barcode>[
            Barcode(rawValue: '  M02-W3-SCANNED-BARCODE  '),
          ],
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final barcodeField = tester.widget<TextFormField>(
        find.byType(TextFormField).first,
      );
      expect(barcodeField.controller!.text, 'M02-W3-SCANNED-BARCODE');
      expect(find.byTooltip(tr.text('scan_with_camera')), findsOneWidget);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W3-BAR-001-P-02 product viewer cannot enter barcode editing or scanner flow',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await _setProductSession(
        store,
        userId: 'm02-w3-barcode-viewer',
        permissions: <String>{AppPermission.productsView},
      );
      await tester.pumpWidget(_productsApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final addProduct = find.text(tr.text('add_product'));
      expect(addProduct, findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.ancestor(
          of: addProduct,
          matching: find.byType(OutlinedButton),
        ).first).onPressed,
        isNull,
      );
      await tester.tap(addProduct);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byTooltip(tr.text('scan_with_camera')), findsNothing);
      expect(store.catalog.products, isEmpty);
    },
  );
}

class _FakeMobileScannerPlatform extends MobileScannerPlatform {
  final StreamController<BarcodeCapture> _barcodeStreamController =
      StreamController<BarcodeCapture>.broadcast();

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodeStreamController.stream;

  @override
  Stream<TorchState> get torchStateStream =>
      Stream<TorchState>.value(TorchState.unavailable);

  @override
  Stream<double> get zoomScaleStateStream => Stream<double>.value(1);

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async =>
      const MobileScannerViewAttributes(
        cameraDirection: CameraFacing.back,
        currentTorchMode: TorchState.unavailable,
        size: Size(200, 200),
        numberOfCameras: 1,
      );

  @override
  Widget buildCameraView() => const SizedBox.square(dimension: 100);

  void addBarcode(BarcodeCapture barcodeCapture) {
    _barcodeStreamController.add(barcodeCapture);
  }

  @override
  Future<void> dispose() => _barcodeStreamController.isClosed
      ? Future<void>.value()
      : _barcodeStreamController.close();
}
