import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'runtime_audit_r17_a01_w3_acc008_retry_test.dart' as acc008;
import 'runtime_audit_r17_a01_w3_acc010_retry_test.dart' as acc010;

String _source(String path) => File(path).readAsStringSync();

void main() {
  acc008.main();
  acc010.main();

  test('mounted cash and payment dialogs retain their retry identities', () {
    final cash = _source('lib/features/accounting/accounting_page_advanced_cash.dart');
    expect(cash, contains('final pending = _pendingCashLocationRequest;'));
    expect(cash, contains('pending?.code ??'));
    expect(cash, contains('code: request.code,'));
    expect(cash, contains('await AccountingService.createCashLocation('));

    final payment = _source('lib/features/accounting/accounting_page_advanced_operations.dart');
    expect(payment, contains('final pending = _pendingPaymentAccountRequest;'));
    expect(payment, contains('pending?.requestId ??'));
    expect(payment, contains('requestId: request.requestId,'));
    expect(payment, contains('await AccountingService.createPaymentAccount('));
  });
}
