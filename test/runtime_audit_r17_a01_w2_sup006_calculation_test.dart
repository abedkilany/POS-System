import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/models/account_transaction.dart';
import 'package:ventio/models/store_profile.dart';

int _indexOfBytes(List<int> bytes, List<int> needle, int start) {
  for (var index = start; index <= bytes.length - needle.length; index++) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

int _lastIndexOfBytes(List<int> bytes, List<int> needle, int before) {
  for (var index = before - needle.length; index >= 0; index--) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

String _extractPdfLiteralText(List<int> bytes) {
  const streamMarker = <int>[115, 116, 114, 101, 97, 109, 10];
  const dictionaryMarker = <int>[60, 60];
  final decoded = StringBuffer();
  var cursor = 0;
  while (true) {
    final streamIndex = _indexOfBytes(bytes, streamMarker, cursor);
    if (streamIndex < 0) break;
    final dictionaryStart = _lastIndexOfBytes(
      bytes,
      dictionaryMarker,
      streamIndex,
    );
    if (dictionaryStart < 0) {
      throw const FormatException('PDF stream dictionary is missing.');
    }
    final dictionary = latin1.decode(bytes.sublist(dictionaryStart, streamIndex));
    final lengthMatch = RegExp(r'/Length\s+(\d+)\b').firstMatch(dictionary);
    if (lengthMatch == null) {
      throw const FormatException('PDF stream length is missing.');
    }
    final streamStart = streamIndex + streamMarker.length;
    final streamEnd = streamStart + int.parse(lengthMatch.group(1)!);
    if (streamEnd > bytes.length) {
      throw const FormatException('PDF stream is truncated.');
    }
    final streamBytes = bytes.sublist(streamStart, streamEnd);
    final decodedBytes = dictionary.contains('/FlateDecode')
        ? ZLibDecoder().convert(streamBytes)
        : streamBytes;
    decoded.write(latin1.decode(decodedBytes));
    cursor = streamEnd;
  }

  return RegExp(r'\(((?:\\.|[^\\)])*)\)')
      .allMatches(decoded.toString())
      .map((match) => match.group(1)!)
      .map((value) => value
          .replaceAll(r'\(', '(')
          .replaceAll(r'\)', ')')
          .replaceAll(r'\\', '\\'))
      .join(' ');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A01-W2-SUP006-CALCULATION supplier statement signs totals filters interval and renders amounts',
    () async {
      final from = DateTime.utc(2038, 2, 1);
      final to = DateTime.utc(2038, 2, 28, 23, 59, 59, 999);
      const supplierId = 'supplier-r17-sup006';
      const supplierName = 'R17 statement supplier';
      final transactions = <AccountTransaction>[
        AccountTransaction(
          id: 'prior-credit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: DateTime.utc(2038, 1, 31, 23, 59, 59, 999),
          type: 'purchaseInvoice',
          referenceId: 'prior-credit',
          referenceNo: 'SUP-006-PRIOR',
          credit: 52.5,
        ),
        AccountTransaction(
          id: 'invoice-credit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: from,
          type: 'purchaseInvoice',
          referenceId: 'invoice-credit',
          referenceNo: 'SUP-006-INVOICE',
          credit: 100,
        ),
        AccountTransaction(
          id: 'payment-debit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: DateTime.utc(2038, 2, 10, 12),
          type: 'paymentPaid',
          referenceId: 'payment-debit',
          referenceNo: 'SUP-006-PAYMENT',
          debit: 33.25,
        ),
        AccountTransaction(
          id: 'end-boundary-debit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: to,
          type: 'adjustment',
          referenceId: 'end-boundary-debit',
          referenceNo: 'SUP-006-END',
          debit: 0.006,
        ),
        AccountTransaction(
          id: 'deleted-debit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: DateTime.utc(2038, 2, 12),
          type: 'adjustment',
          referenceId: 'deleted-debit',
          referenceNo: 'SUP-006-DELETED',
          debit: 900,
          deletedAt: DateTime.utc(2038, 2, 13),
        ),
        AccountTransaction(
          id: 'future-credit',
          accountType: 'supplier',
          accountId: supplierId,
          accountName: supplierName,
          date: DateTime.utc(2038, 3, 1),
          type: 'purchaseInvoice',
          referenceId: 'future-credit',
          referenceNo: 'SUP-006-FUTURE',
          credit: 700,
        ),
      ];

      final calculation = AccountStatementPdfService.calculateAccountStatement(
        transactions: transactions,
        from: from,
        to: to,
      );
      expect(calculation.openingBalance, -52.5);
      expect(
        calculation.lines.map((line) => line.reference).toList(),
        <String>['SUP-006-INVOICE', 'SUP-006-PAYMENT', 'SUP-006-END'],
      );
      expect(
        calculation.lines.map((line) => line.balance).toList(),
        <double>[-152.5, -119.25, -119.244],
      );
      expect(calculation.totalDebit, 33.256);
      expect(calculation.totalCredit, 100);
      expect(calculation.closingBalance, -119.244);

      const profile = StoreProfile.defaults;
      expect(formatUsdReferenceAmount(-52.5, profile), r'$-52.50');
      expect(formatUsdReferenceAmount(-119.244, profile), r'$-119.24');
      expect(formatUsdReferenceAmount(33.256, profile), r'$33.26');
      expect(formatUsdReferenceAmount(100, profile), r'$100.00');

      final pdf = await AccountStatementPdfService.buildAccountStatementPdf(
        accountType: 'supplier',
        accountName: supplierName,
        transactions: transactions,
        from: from,
        to: to,
        profile: profile,
        locale: const Locale('en'),
      );
      final rawPdf = latin1.decode(pdf, allowInvalid: true);
      expect(rawPdf.startsWith('%PDF-'), isTrue);
      expect(rawPdf, contains('/FontFile2'));
      final renderedText = _extractPdfLiteralText(pdf);
      for (final semanticValue in <String>[
        'SUP-006-INVOICE',
        'SUP-006-PAYMENT',
        'SUP-006-END',
        r'$-52.50',
        r'$33.26',
        r'$100.00',
        r'$-119.24',
      ]) {
        expect(renderedText, contains(semanticValue), reason: semanticValue);
      }
      expect(renderedText, isNot(contains('SUP-006-DELETED')));
      expect(renderedText, isNot(contains('SUP-006-FUTURE')));
    },
  );
}
