import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/customer_receivables_pdf_service.dart';
import 'package:ventio/models/store_profile.dart';

void main() {
  test(
    'AUD-T01C-R17-A01-W2-CUS008-CALCULATION unpaid customer PDF uses positive balances and independent total',
    () async {
      final report = CustomerReceivablesReport.fromRows(
        const <CustomerReceivableRow>[
          CustomerReceivableRow(
            name: 'Smaller receivable',
            phone: '555-0101',
            balance: 30.25,
          ),
          CustomerReceivableRow(
            name: 'Largest receivable',
            phone: '555-0102',
            balance: 75.5,
          ),
          CustomerReceivableRow(
            name: 'Settled account',
            phone: '555-0103',
            balance: 0,
          ),
          CustomerReceivableRow(
            name: 'Overpaid account',
            phone: '555-0104',
            balance: -12,
          ),
          CustomerReceivableRow(
            name: 'Below threshold',
            phone: '555-0105',
            balance: 0.0001,
          ),
        ],
      );

      expect(
        report.customers.map((customer) => customer.name).toList(),
        <String>['Largest receivable', 'Smaller receivable'],
      );
      expect(
        report.customers.map((customer) => customer.balance).toList(),
        <double>[75.5, 30.25],
      );
      expect(report.total, 105.75);

      final pdf = await CustomerReceivablesPdfService.build(
        report: report,
        profile: StoreProfile.defaults,
        locale: const Locale('en'),
      );
      // Production generation uses the embedded font theme. This verifies
      // the report model feeding the rendered row/summary values and artifact
      // creation, without claiming decoded text or printer delivery.
      expect(pdf.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(pdf.length, greaterThan(500));
    },
  );
}
