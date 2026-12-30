import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/models/store_profile.dart';

const _profile = StoreProfile(
  name: 'Batch 27 store',
  phone: '555-0100',
  address: '1 Test Street',
  currency: 'USD',
  footerNote: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('accepted same print intent is suppressed after receipt readback', () async {
    var dispatches = 0;
    Future<PrintDispatchOutcome> send() async {
      dispatches++;
      return PrintDispatchOutcome.accepted;
    }

    final first = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-1',
      intentFingerprint: 'products=A,B;prices=10,20',
      send: send,
    );
    await (await SharedPreferences.getInstance()).reload();
    final replay = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-1',
      intentFingerprint: 'products=A,B;prices=10,20',
      send: send,
    );

    expect(first, PrintDispatchOutcome.accepted);
    expect(replay, PrintDispatchOutcome.accepted);
    expect(dispatches, 1);
    expect(
      await PrintIntentReceipts.lookup(
        profile: _profile,
        documentKey: 'price-list',
        requestId: 'price-list:run-1',
        intentFingerprint: 'products=A,B;prices=10,20',
      ),
      PrintDispatchOutcome.accepted,
    );
  });

  test('unknown outcome persists and blocks silent same-ID replay', () async {
    var dispatches = 0;
    final outcome = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-unknown',
      intentFingerprint: 'products=A;prices=10',
      send: () async {
        dispatches++;
        throw const PrintDispatchUnknown('native dispatch returned no result');
      },
    );
    final replay = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-unknown',
      intentFingerprint: 'products=A;prices=10',
      send: () async {
        dispatches++;
        return PrintDispatchOutcome.accepted;
      },
    );

    expect(outcome, PrintDispatchOutcome.unknown);
    expect(replay, PrintDispatchOutcome.unknown);
    expect(dispatches, 1);
  });

  test('rejected and pre-dispatch failed requests remain retryable', () async {
    var dispatches = 0;
    final rejected = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-retry',
      intentFingerprint: 'products=A;prices=10',
      send: () async {
        dispatches++;
        return PrintDispatchOutcome.rejected;
      },
    );
    final accepted = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-retry',
      intentFingerprint: 'products=A;prices=10',
      send: () async {
        dispatches++;
        return PrintDispatchOutcome.accepted;
      },
    );

    expect(rejected, PrintDispatchOutcome.rejected);
    expect(accepted, PrintDispatchOutcome.accepted);
    expect(dispatches, 2);
  });

  test('pre-dispatch exception permits same-ID retry', () async {
    await expectLater(
      PrintIntentReceipts.dispatch(
        profile: _profile,
        documentKey: 'price-list',
        requestId: 'price-list:pre-dispatch',
        intentFingerprint: 'products=A;prices=10',
        send: () async => throw StateError('PDF could not be built'),
      ),
      throwsA(isA<StateError>()),
    );
    final retry = await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:pre-dispatch',
      intentFingerprint: 'products=A;prices=10',
      send: () async => PrintDispatchOutcome.accepted,
    );
    expect(retry, PrintDispatchOutcome.accepted);
  });

  test('concurrent different scopes preserve both durable receipts', () async {
    final release = Completer<void>();
    final started = Completer<void>();
    var starts = 0;
    Future<PrintDispatchOutcome> send() async {
      starts++;
      if (starts == 2) started.complete();
      await release.future;
      return PrintDispatchOutcome.accepted;
    }

    final first = PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:scope-a',
      intentFingerprint: 'A',
      send: send,
    );
    final second = PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'delivery-note',
      requestId: 'delivery-note:scope-b',
      intentFingerprint: 'B',
      send: send,
    );
    await started.future;
    release.complete();
    await Future.wait(<Future<PrintDispatchOutcome>>[first, second]);
    await (await SharedPreferences.getInstance()).reload();

    expect(
      await PrintIntentReceipts.lookup(
        profile: _profile,
        documentKey: 'price-list',
        requestId: 'price-list:scope-a',
        intentFingerprint: 'A',
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(
      await PrintIntentReceipts.lookup(
        profile: _profile,
        documentKey: 'delivery-note',
        requestId: 'delivery-note:scope-b',
        intentFingerprint: 'B',
      ),
      PrintDispatchOutcome.accepted,
    );
  });

  test('overlapping same ID with changed payload is rejected', () async {
    final release = Completer<void>();
    final started = Completer<void>();
    final first = PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:overlap',
      intentFingerprint: 'A',
      send: () async {
        started.complete();
        await release.future;
        return PrintDispatchOutcome.accepted;
      },
    );
    await started.future;

    await expectLater(
      PrintIntentReceipts.dispatch(
        profile: _profile,
        documentKey: 'price-list',
        requestId: 'price-list:overlap',
        intentFingerprint: 'changed payload',
        send: () async => PrintDispatchOutcome.accepted,
      ),
      throwsA(isA<StateError>()),
    );
    release.complete();
    await first;
  });

  test('request ID cannot be reused for another payload', () async {
    await PrintIntentReceipts.dispatch(
      profile: _profile,
      documentKey: 'price-list',
      requestId: 'price-list:run-mismatch',
      intentFingerprint: 'products=A;prices=10',
      send: () async => PrintDispatchOutcome.accepted,
    );

    await expectLater(
      PrintIntentReceipts.dispatch(
        profile: _profile,
        documentKey: 'price-list',
        requestId: 'price-list:run-mismatch',
        intentFingerprint: 'products=A;prices=11',
        send: () async => PrintDispatchOutcome.accepted,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('barcode options transaction is independent from dispatch outcome', () {
    final page = File('lib/features/barcode/barcode_labels_page.dart')
        .readAsStringSync();
    final save = page.indexOf('await _saveLastPrintOptions(options)');
    final dispatch = page.indexOf('_dispatchLabelsWithOutcomeChoice(');
    expect(save, greaterThanOrEqualTo(0));
    expect(dispatch, greaterThan(save));
    expect(page, contains('final previous = <String, Object?>'));
    expect(page, contains('if (!await write)'));
    expect(page, contains('await logoFile.writeAsBytes(previousLogo, flush: true)'));
    expect(page, contains('final accepted = await Printing.layoutPdf('));
    expect(page, contains('if (!accepted && mounted)'));
    expect(page, contains('barcode_print_outcome_unknown'));
  });
}
