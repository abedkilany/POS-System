import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SET-021-C-01 concurrent forced settings feedback requests each vibrate',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
      await tester.runAsync(() => BarcodeFeedbackService.saveSettings(
            const BarcodeFeedbackSettings(
              soundEnabled: false,
              vibrationEnabled: true,
              volume: 0.85,
            ),
          ));

      var observedHaptics = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') observedHaptics += 1;
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(_settings(store));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Devices'));
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(SettingsPage));
      final labels = AppLocalizations.of(page);
      final feedbackButton = tester.widget<OutlinedButton>(
        find.widgetWithText(
          OutlinedButton,
          labels.text('test_scanner_feedback'),
        ),
      );
      expect(feedbackButton.onPressed, isNotNull);

      await tester.runAsync(() async {
        for (var index = 0; index < 24; index += 1) {
          feedbackButton.onPressed!();
        }
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (observedHaptics < 24) {
          if (DateTime.now().isAfter(deadline)) {
            throw StateError('Forced feedback requests did not all vibrate.');
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });

      expect(observedHaptics, 24);
      expect(BarcodeFeedbackService.canPlayNow, isFalse);
    },
  );
}
