import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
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
