import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SET-021-C-01 concurrent feedback requests share cooldown admission',
    () async {
      await support.readyPhase5SqliteStore();
      await BarcodeFeedbackService.saveSettings(
        const BarcodeFeedbackSettings(
          soundEnabled: false,
          vibrationEnabled: true,
          volume: 0.85,
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!BarcodeFeedbackService.canPlayNow) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Barcode feedback cooldown did not expire.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      var observedHaptics = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') observedHaptics += 1;
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));

      final results = await Future.wait<bool>(
        List<Future<bool>>.generate(24, (_) => BarcodeFeedbackService.play()),
      );
      expect(results, everyElement(isFalse));
      expect(observedHaptics, 1);
      expect(BarcodeFeedbackService.canPlayNow, isFalse);
    },
  );
}
