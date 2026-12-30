import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/src/interface.dart';
import 'package:ventio/core/services/invoice_pdf_service.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/store_profile.dart';

int _indexOfBytes(List<int> bytes, List<int> needle, int start) {
  for (var index = start; index <= bytes.length - needle.length; index += 1) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset += 1) {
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
  for (var index = before - needle.length; index >= 0; index -= 1) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset += 1) {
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
    final dictionaryStart = _lastIndexOfBytes(bytes, dictionaryMarker, streamIndex);
    if (dictionaryStart < 0) {
      throw const FormatException('PDF stream dictionary is missing.');
    }
    final dictionary = latin1.decode(bytes.sublist(dictionaryStart, streamIndex));
    final lengthMatch = RegExp(r'/Length\s+(\d+)\b').firstMatch(dictionary);
    if (lengthMatch == null) throw const FormatException('PDF stream length is missing.');
    final streamStart = streamIndex + streamMarker.length;
    final streamEnd = streamStart + int.parse(lengthMatch.group(1)!);
    if (streamEnd > bytes.length) throw const FormatException('PDF stream is truncated.');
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

class _CaptureSharePlatform extends PrintingPlatform {
  _CaptureSharePlatform({this.accepted = true});

  final bool accepted;
  Uint8List? output;
  String? filename;

  @override
  Future<bool> sharePdf(
    Uint8List bytes,
    String filename,
    Rect bounds,
    String? subject,
    String? body,
    List<String>? emails,
  ) async {
    this.output = bytes;
    this.filename = filename;
    return accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('shared invoice PDF contains fixture values in configured display currencies', () async {
    final defaults = StoreProfile.defaults;
    final profile = defaults.copyWith(
      priceDisplayMode: 'multiple',
      priceDisplayCurrencies: const <String>['USD', 'LBP'],
      currencies: <FinancialCurrency>[
        defaults.currencyByCode('USD'),
        defaults.currencyByCode('LBP').copyWith(
          roundingStep: 1000,
          roundingMethod: 'up',
        ),
      ],
      exchangeRates: <CurrencyExchangeRate>[
        CurrencyExchangeRate(
          id: 'r17-usd-lbp',
          fromCurrency: 'USD',
          toCurrency: 'LBP',
          rate: 1500,
          effectiveAt: DateTime(2020, 1, 1),
        ),
      ],
    );
    final sale = Sale(
      id: 'r17-sal019-calculation',
      invoiceNo: 'R17-SHARE-01',
      customerName: 'Share Calculation Customer',
      date: DateTime(2026, 2, 3, 10),
      status: 'Paid',
      discount: 3.21,
      items: const <SaleItem>[
        SaleItem(productId: 'r17-share-a', productName: 'Fixture Coffee', quantity: 2, unitPrice: 10.01),
        SaleItem(productId: 'r17-share-b', productName: 'Fixture Tea', quantity: 3, unitPrice: 4.51),
      ],
    );
    expect(sale.subtotal, 33.55);
    expect(sale.total, closeTo(30.34, 0.000001));

    final platform = _CaptureSharePlatform();
    final originalPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = platform;
    try {
      await InvoicePdfService.shareInvoice(sale: sale, profile: profile);
    } finally {
      PrintingPlatform.instance = originalPlatform;
    }

    expect(platform.filename, 'R17-SHARE-01.pdf');
    final bytes = platform.output;
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    final renderedText = _extractPdfLiteralText(bytes);
    for (final displayValue in <String>[
      r'$ 20.02', 'LBP 31000',
      r'$ 13.53', 'LBP 21000',
      r'$ 33.55', 'LBP 51000',
      r'$ 3.21', 'LBP 5000',
      r'$ 30.34', 'LBP 46000',
    ]) {
      expect(renderedText, contains(displayValue), reason: displayValue);
    }
  });

  test('invoice share returns the platform dispatch result', () async {
    final sale = Sale(
      id: 'r17-sal019-share-result',
      invoiceNo: 'R17-SHARE-RESULT',
      customerName: 'Share Result Customer',
      date: DateTime(2026, 2, 3),
      status: 'Paid',
      discount: 0,
      items: const <SaleItem>[
        SaleItem(
          productId: 'r17-share-result-item',
          productName: 'Dispatch Result Fixture',
          quantity: 1,
          unitPrice: 7.25,
        ),
      ],
    );
    final platform = _CaptureSharePlatform(accepted: false);
    final originalPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = platform;
    try {
      expect(
        await InvoicePdfService.shareInvoice(
          sale: sale,
          profile: StoreProfile.defaults,
        ),
        isFalse,
      );
    } finally {
      PrintingPlatform.instance = originalPlatform;
    }
    expect(platform.filename, 'R17-SHARE-RESULT.pdf');
    expect(String.fromCharCodes(platform.output!.take(5)), '%PDF-');
  });
}
