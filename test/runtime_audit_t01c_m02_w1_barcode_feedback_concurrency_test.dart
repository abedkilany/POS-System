import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SET-021-C-01 concurrent feedback requests share cooldown admission',
    () async {
      await support.readyPhase5SqliteStore();
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!BarcodeFeedbackService.canPlayNow) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Barcode feedback cooldown did not expire.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      final first = BarcodeFeedbackService.play();
      final second = BarcodeFeedbackService.playError();
      expect(BarcodeFeedbackService.canPlayNow, isFalse);
      final results = await Future.wait(<Future<bool>>[first, second]);
      expect(results, hasLength(2));
      expect(results.last, isFalse);
      expect(BarcodeFeedbackService.canPlayNow, isFalse);
    },
  );
}
