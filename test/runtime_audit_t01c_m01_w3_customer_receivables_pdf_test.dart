import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/customer_receivables_pdf_service.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test('customer receivables report builds a PDF for unpaid balances',
      () async {
    final bytes = await CustomerReceivablesPdfService.build(
      customers: const <CustomerReceivableRow>[
        CustomerReceivableRow(
          name: 'M01 W3 receivables customer',
          phone: '555-0310',
          balance: 24,
        ),
      ],
      profile: StoreProfile.defaults,
      locale: const Locale('en'),
    );

    expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
    expect(bytes.length, greaterThan(500));
  });

  test('empty customer receivables report still builds a PDF', () async {
    final bytes = await CustomerReceivablesPdfService.build(
      customers: const <CustomerReceivableRow>[],
      profile: StoreProfile.defaults,
      locale: const Locale('en'),
    );

    expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
    expect(bytes.length, greaterThan(500));
  });
}
