import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/barcode/barcode_scanner_page.dart';

void main() {
  // AUD-T01C-M02-W3-BAR-001-CALCULATION
  testWidgets(
    'AUD-T01C-M02-W3-BAR001-IO scanner capture returns one trimmed decoded value',
    (tester) async {
      final previousPlatform = MobileScannerPlatform.instance;
      final fakePlatform = _FakeMobileScannerPlatform();
      final result = Completer<String?>();
      MobileScannerPlatform.instance = fakePlatform;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        MobileScannerPlatform.instance = previousPlatform;
        await fakePlatform.dispose();
      });

      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[
            Locale('en'),
            Locale('ar'),
            Locale('fr'),
          ],
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  unawaited(
                    Navigator.of(context)
                        .push<String>(
                      MaterialPageRoute<String>(
                        builder: (_) => const BarcodeScannerPage(),
                      ),
                    )
                        .then(result.complete),
                  );
                },
                child: const Text('Open scanner'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open scanner'));
      await tester.pumpAndSettle();

      fakePlatform.addBarcode(
        const BarcodeCapture(
          barcodes: <Barcode>[
            Barcode(rawValue: null),
            Barcode(rawValue: '   '),
            Barcode(rawValue: '  0012345678905  '),
            Barcode(rawValue: 'SECOND-RESULT'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(await result.future, '0012345678905');
      expect(find.text('Open scanner'), findsOneWidget);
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
