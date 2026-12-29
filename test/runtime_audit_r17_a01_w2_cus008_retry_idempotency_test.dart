import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'AUD-T01C-R17-A01-W2-CUS008-RETRY unknown dispatch and accepted reprint require explicit choice',
    () {
      final service = File(
        'lib/core/services/customer_receivables_pdf_service.dart',
      ).readAsStringSync();
      final page = File('lib/features/customers/customers_page.dart')
          .readAsStringSync();

      expect(service, contains('Future<PrintDispatchOutcome> print('));
      expect(service, contains('PrintService.printPdfWithOutcome('));

      expect(page, contains('if (_printingReceivables) return;'));
      expect(page, contains('if (_acceptedReceivablesReport &&'));
      expect(page, contains("title: 'Reprint unpaid accounts?'"));
      expect(page, contains('outcome == PrintDispatchOutcome.accepted'));
      expect(page, contains('outcome == PrintDispatchOutcome.unknown'));
      expect(page, contains("title: 'Print status unknown'"));
      expect(page, contains("acceptLabel: 'Print again'"));
      expect(page, contains('final retryOutcome = await CustomerReceivablesPdfService.print('));
      expect(
        page,
        contains("label: Text(_acceptedReceivablesReport\n                        ? 'Reprint unpaid customer accounts'"),
      );
    },
  );
}
