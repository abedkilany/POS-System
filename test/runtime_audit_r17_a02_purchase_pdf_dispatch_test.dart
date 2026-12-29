import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/purchase_pdf_service.dart';

void main() {
  test(
    'AUD-T01C-R17-A02-PUR014-RI-01 purchase dispatch suppresses overlap and permits explicit reprint after completion',
    () async {
      final dispatchEntered = Completer<void>();
      final releaseDispatch = Completer<void>();
      var dispatchCount = 0;
      final firstDispatch = PurchasePdfService.dispatchPurchasePrint(
        purchaseId: 'r17-purchase-print-dispatch',
        dispatch: () async {
          dispatchCount += 1;
          dispatchEntered.complete();
          await releaseDispatch.future;
        },
      );
      await dispatchEntered.future;

      final overlappingDispatch =
          await PurchasePdfService.dispatchPurchasePrint(
        purchaseId: 'r17-purchase-print-dispatch',
        dispatch: () async {
          dispatchCount += 1;
        },
      );
      expect(overlappingDispatch, isFalse);
      expect(dispatchCount, 1);

      releaseDispatch.complete();
      expect(await firstDispatch, isTrue);

      final explicitReprint = await PurchasePdfService.dispatchPurchasePrint(
        purchaseId: 'r17-purchase-print-dispatch',
        dispatch: () async {
          dispatchCount += 1;
        },
      );
      expect(explicitReprint, isTrue);
      expect(dispatchCount, 2);

      await expectLater(
        PurchasePdfService.dispatchPurchasePrint(
          purchaseId: 'r17-purchase-print-dispatch',
          dispatch: () async => throw StateError('post-layout dispatch error'),
        ),
        throwsStateError,
      );
      expect(
        await PurchasePdfService.dispatchPurchasePrint(
          purchaseId: 'r17-purchase-print-dispatch',
          dispatch: () async {
            dispatchCount += 1;
          },
        ),
        isTrue,
      );
      expect(dispatchCount, 3);
    },
  );
}
