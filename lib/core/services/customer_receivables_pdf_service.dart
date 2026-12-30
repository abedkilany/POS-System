import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../models/print_settings.dart';
import '../../models/store_profile.dart';
import '../utils/currency_utils.dart';
import 'print_intent_receipt_service.dart';
import 'print_service.dart';
import 'professional_pdf_theme.dart';

class CustomerReceivableRow {
  const CustomerReceivableRow({
    required this.name,
    required this.phone,
    required this.balance,
  });

  final String name;
  final String phone;
  final double balance;
}

class CustomerReceivablesReport {
  const CustomerReceivablesReport({
    required this.customers,
    required this.total,
  });

  final List<CustomerReceivableRow> customers;
  final double total;

  factory CustomerReceivablesReport.fromRows(
    Iterable<CustomerReceivableRow> rows,
  ) {
    final customers = rows
        .where((customer) => customer.balance > 0.0001)
        .toList(growable: false)
      ..sort((left, right) {
        final byBalance = right.balance.compareTo(left.balance);
        if (byBalance != 0) return byBalance;
        final byName = left.name.compareTo(right.name);
        return byName != 0 ? byName : left.phone.compareTo(right.phone);
      });
    final total =
        customers.fold<double>(0, (sum, customer) => sum + customer.balance);
    return CustomerReceivablesReport(
      customers: List<CustomerReceivableRow>.unmodifiable(customers),
      total: total,
    );
  }
}

class CustomerReceivablesPdfService {
  static Future<Uint8List> build({
    required CustomerReceivablesReport report,
    required StoreProfile profile,
    required Locale locale,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final isArabic = locale.languageCode == 'ar';
    final theme = await ProfessionalPdfTheme.loadTheme();
    final pdf = pw.Document(theme: theme);
    final customers = report.customers;
    final title =
        isArabic ? 'حسابات الزبائن غير المسددة' : 'Unpaid Customer Accounts';
    final headers = isArabic
        ? ['الزبون', 'الهاتف', 'الرصيد المستحق']
        : ['Customer', 'Phone', 'Amount due'];
    final data = customers
        .map((item) => [
              item.name,
              item.phone,
              formatUsdReferenceAmount(item.balance, profile),
            ])
        .toList(growable: false);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.fromLTRB(24, 22, 24, 22),
        textDirection: isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        header: (context) => context.pageNumber == 1
            ? ProfessionalPdfTheme.header(
                profile: profile,
                title: title,
                englishTitle: 'UNPAID CUSTOMER ACCOUNTS',
                isArabic: isArabic,
                meta: [
                  MapEntry(isArabic ? 'عدد الزبائن' : 'Customers',
                      '${customers.length}'),
                ],
              )
            : ProfessionalPdfTheme.compactHeader(
                profile: profile, title: title),
        footer: (context) => ProfessionalPdfTheme.footer(
          context: context,
          profile: profile,
          isArabic: isArabic,
        ),
        build: (_) => [
          if (customers.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 30),
              child: pw.Center(
                child: pw.Text(isArabic
                    ? 'لا توجد حسابات غير مسددة.'
                    : 'There are no unpaid customer accounts.'),
              ),
            )
          else ...[
            ProfessionalPdfTheme.table(headers: headers, data: data),
            pw.SizedBox(height: 14),
            ProfessionalPdfTheme.summaryBox(
              isArabic: isArabic,
              highlightIndex: 0,
              rows: [
                MapEntry(
                  isArabic ? 'إجمالي المبالغ المستحقة' : 'Total amount due',
                  formatUsdReferenceAmount(report.total, profile),
                ),
              ],
            ),
          ],
        ],
      ),
    );
    return pdf.save();
  }

  static Future<PrintDispatchOutcome> print({
    required BuildContext context,
    required CustomerReceivablesReport report,
    required StoreProfile profile,
    required Locale locale,
    required Map<String, String> intentScope,
    required String requestId,
  }) =>
    PrintIntentReceiptService.dispatch(
      scope: intentScope,
      requestId: requestId,
      fingerprint: intentFingerprint(report, profile, locale),
      classifySendExceptionsAsPreflight: true,
      send: () => PrintService.printPdfWithOutcome(
      context: context,
      profile: profile,
      documentKey: PrintDocumentKeys.customerReceivables,
      bytesBuilder: (selection) => build(
        report: report,
        profile: profile,
        locale: locale,
        pageFormat: PrintService.pageFormatFor(
          selection.format,
          fallback: PdfPageFormat.a4,
        ),
      ),
      name: 'unpaid-customer-accounts',
        defaultFormat: PdfPageFormat.a4,
      ),
    );

  static String intentFingerprint(
    CustomerReceivablesReport report,
    StoreProfile profile,
    Locale locale,
  ) =>
      PrintIntentReceiptService.fingerprintFor([
        for (final row in report.customers) [row.name, row.phone, row.balance],
        report.total,
        profile.toJson(),
        locale.toLanguageTag(),
      ]);
}
