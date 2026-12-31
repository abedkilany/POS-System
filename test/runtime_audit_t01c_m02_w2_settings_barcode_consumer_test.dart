import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-SET-018-X-01 settings feedback preference reaches sale barcode consumer',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final audioCalls = <MethodCall>[];
      var hapticCalls = 0;
      const audioChannel = MethodChannel('xyz.luan/audioplayers');
      const globalAudioChannel = MethodChannel('xyz.luan/audioplayers.global');
      const audioEventCodec = StandardMethodCodec();
      const audioEventChannel =
          'xyz.luan/audioplayers/events/ventio_barcode_feedback';
      messenger.setMockMethodCallHandler(audioChannel, (call) async {
        audioCalls.add(call);
        return null;
      });
      messenger.setMockMethodCallHandler(globalAudioChannel, (_) async => null);
      messenger.setMockMessageHandler(audioEventChannel, (message) async {
        final call = audioEventCodec.decodeMethodCall(message);
        if (call.method == 'listen' || call.method == 'cancel') {
          return audioEventCodec.encodeSuccessEnvelope(null);
        }
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') hapticCalls += 1;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(audioChannel, null);
        messenger.setMockMethodCallHandler(globalAudioChannel, null);
        messenger.setMockMessageHandler(audioEventChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await BarcodeFeedbackService.saveSettings(
        const BarcodeFeedbackSettings(
          soundEnabled: false,
          vibrationEnabled: false,
          volume: 0.42,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(
          body: SettingsPage(
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_devices')));
      await tester.pumpAndSettle();
      final soundSetting = find.widgetWithText(
        SwitchListTile,
        tr.text('scanner_feedback_sound'),
      );
      final vibrationSetting = find.widgetWithText(
        SwitchListTile,
        tr.text('scanner_feedback_vibration'),
      );
      expect(soundSetting, findsOneWidget);
      expect(vibrationSetting, findsOneWidget);
      await tester.tap(soundSetting);
      await tester.pumpAndSettle();
      await tester.tap(vibrationSetting);
      await tester.pumpAndSettle();
      expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().volume, 0.42);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: SalesPage(store: store)),
      ));
      await tester.pumpAndSettle();
      final barcodeField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('scan_barcode'),
      );
      expect(barcodeField, findsOneWidget);
      await tester.enterText(barcodeField, 'W2-SET-018-NOT-REGISTERED');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (hapticCalls == 0 ||
            !audioCalls.any((call) => call.method == 'setVolume') ||
            !audioCalls.any((call) => call.method == 'setSourceUrl') ||
            !audioCalls.any((call) => call.method == 'resume')) {
          if (DateTime.now().isAfter(deadline)) {
            throw StateError('Sale barcode feedback did not reach the audio/haptic consumers.');
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });

      final volumeCall = audioCalls.singleWhere(
        (call) => call.method == 'setVolume',
      );
      expect((volumeCall.arguments as Map<Object?, Object?>)['volume'], 0.42);
      expect(audioCalls.any((call) => call.method == 'setSourceUrl'), isTrue);
      expect(hapticCalls, 1);
    },
  );
}
