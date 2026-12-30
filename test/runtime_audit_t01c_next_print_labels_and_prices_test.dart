import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/print_intent_receipt_service.dart';
import 'package:ventio/core/services/print_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart' as m03;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PRD-023 accepted label intent survives preference cache and SQLite reopen', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      't01c-prd023-print-receipt-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final databaseFile = File('${tempDirectory.path}/business.sqlite');
    final firstFixture = await m03.M03Fixture.open(file: databaseFile);
    const scope = <String, String>{
      'storeId': 't01c-prd023-store',
      'branchId': 't01c-prd023-branch',
      'deviceId': 't01c-prd023-device',
      'actorId': 't01c-prd023-actor',
      'documentKey': 'barcode_labels',
      'action': 'print_product_labels',
      'documentId': 't01c-prd023-item',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String, Object?>{'productId': 't01c-prd023-item', 'quantity': 2},
    );
    final requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 1);
    await firstFixture.close();

    // Opening the same SQLite file resets the mocked preferences and all
    // in-memory service state, so only the durable receipt/intent can replay.
    final reopenedFixture = await m03.M03Fixture.open(file: databaseFile);
    final reopenedId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    expect(reopenedId, requestId);
    expect(
      PrintIntentReceiptService.isAccepted(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
      ),
      isTrue,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 1, reason: 'accepted same-intent replay never re-dispatches');
    await reopenedFixture.close();
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getKeys().map(preferences.getString).whereType<String>(),
      isNot(contains(requestId)),
    );
  });

  test('PRD-023 label and price callers gate accepted replay behind fresh intent', () {
    final labels = File('lib/features/barcode/barcode_labels_page.dart')
        .readAsStringSync();
    final prices = File('lib/features/products/products_page_methods_02.dart')
        .readAsStringSync();

    for (final source in <String>[labels, prices]) {
      final acceptedCheck = source.indexOf('PrintIntentReceiptService.isAccepted(');
      final dispatch = source.indexOf('PrintIntentReceiptService.dispatch(', acceptedCheck);
      final explicitFreshIntent = source.indexOf('freshIntent = true;', acceptedCheck);
      expect(acceptedCheck, greaterThanOrEqualTo(0));
      expect(dispatch, greaterThan(acceptedCheck));
      expect(explicitFreshIntent, greaterThan(acceptedCheck));
      expect(source.substring(acceptedCheck, dispatch), contains('showDialog<bool>'));
      expect(source.substring(acceptedCheck, dispatch), contains('reprint != true'));
      expect(source.substring(acceptedCheck, dispatch), contains('continue;'));
      expect(source, contains('PrintIntentReceiptService.requestId('));
    }
  });

  test('PRD-023 price-list intent persists accepted replay and separates unknown retry', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      't01c-prd023-price-receipt-',
    );
    addTearDown(() => tempDirectory.delete(recursive: true));
    final databaseFile = File('${tempDirectory.path}/business.sqlite');
    var fixture = await m03.M03Fixture.open(file: databaseFile);
    const scope = <String, String>{
      'storeId': 't01c-prd023-store',
      'branchId': 't01c-prd023-branch',
      'deviceId': 't01c-prd023-device',
      'actorId': 't01c-prd023-actor',
      'documentKey': 'price_list',
      'action': 'print_price_list',
      'documentId': 't01c-prd023-selected-products',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String, Object?>{
        'title': 'Price List',
        'fields': <String>['code', 'price'],
        'products': <String>['product-a', 'product-b'],
      },
    );
    final firstId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: firstId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.unknown;
        },
      ),
      PrintDispatchOutcome.unknown,
    );
    expect(sends, 1);
    final freshId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
      freshIntent: true,
    );
    expect(freshId, isNot(firstId));
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: freshId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2);
    await fixture.close();

    fixture = await m03.M03Fixture.open(file: databaseFile);
    final reopenedId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    expect(reopenedId, freshId);
    expect(
      PrintIntentReceiptService.isAccepted(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
      ),
      isTrue,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: reopenedId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2, reason: 'reopen does not replay the accepted price list');
    await fixture.close();

    final source = File('lib/features/products/products_page_methods_02.dart')
        .readAsStringSync();
    expect(source, contains('PriceListPdfService.printPriceListWithOutcome('));
    expect(source, contains("'documentKey': 'price_list'"));
    expect(source, contains("'action': 'print_price_list'"));
  });

  test('PRD-023 definite price-list preflight rejection keeps same request retryable', () async {
    final fixture = await m03.M03Fixture.open();
    addTearDown(fixture.close);
    const scope = <String, String>{
      'storeId': 't01c-prd023-reject-store',
      'documentKey': 'price_list',
      'action': 'print_price_list',
      'documentId': 't01c-prd023-reject-products',
    };
    final fingerprint = PrintIntentReceiptService.fingerprintFor(
      const <String>['preflight-rejection-fixture'],
    );
    final requestId = await PrintIntentReceiptService.requestId(
      scope: scope,
      fingerprint: fingerprint,
    );
    var sends = 0;
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.rejected;
        },
      ),
      PrintDispatchOutcome.rejected,
    );
    expect(
      await PrintIntentReceiptService.dispatch(
        scope: scope,
        requestId: requestId,
        fingerprint: fingerprint,
        send: () async {
          sends++;
          return PrintDispatchOutcome.accepted;
        },
      ),
      PrintDispatchOutcome.accepted,
    );
    expect(sends, 2, reason: 'definite pre-dispatch rejection permits same-intent retry');
  });

  test('BAR-002 saves label settings before external print dispatch', () {
    final source = File('lib/features/barcode/barcode_labels_page.dart')
        .readAsStringSync();
    final saveOptions = source.indexOf('await _saveLastPrintOptions(options);');
    final dispatch = source.indexOf('_dispatchLabelsWithOutcomeChoice(' , saveOptions);

    expect(saveOptions, greaterThanOrEqualTo(0));
    expect(dispatch, greaterThan(saveOptions));
    final transaction = source.substring(
      source.indexOf('Future<void> _saveLastPrintOptions('),
      source.indexOf('\n  @override', source.indexOf('Future<void> _saveLastPrintOptions(')),
    );
    expect(transaction, contains('final previousValues'));
    expect(transaction, contains('final previousLogo'));
    expect(transaction, contains('catch (_)'));
    expect(transaction, contains('await prefs.setString(entry.key, previous)'));
    expect(transaction, contains('await logoFile.writeAsBytes(previousLogo, flush: true)'));
    expect(source, contains('await temporary.rename(logoFile.path)'));
    expect(source, contains('await logoFile.delete()'));
  });
}
