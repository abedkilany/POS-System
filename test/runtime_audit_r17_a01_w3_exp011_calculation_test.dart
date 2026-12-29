import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/models/expense.dart';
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

  test('EXP-011 individual expense PDF formats original and reference amounts',
      () async {
    const profile = StoreProfile(
      name: 'EXP-011 currency store',
      phone: '',
      address: '',
      currency: 'USD',
      footerNote: '',
      defaultSaleInvoiceCurrency: 'USD',
    );
    final expense = Expense(
      id: 'exp011-lbp-original',
      title: 'EXP-011 imported rent',
      category: 'Rent',
      amount: 11.1734,
      originalAmount: 1000000,
      originalCurrency: 'LBP',
      date: DateTime.utc(2037, 2, 15),
      notes: 'Original and reference amount fixture',
      status: 'Posted',
    );
    final amounts = ExpensePdfService.calculateAmounts(
      expense: expense,
      profile: profile,
    );
    expect(amounts.originalAmount, 1000000);
    expect(amounts.originalCurrency, 'LBP');
    expect(amounts.usdReferenceAmount, 11.1734);
    expect(amounts.formattedOriginalAmount, 'LBP 1,000,000');
    expect(amounts.formattedReferenceAmount, r'$11.17');

    final pdf = await ExpensePdfService.buildExpensePdf(
      expense: expense,
      profile: profile,
    );
    final pdfObjects = latin1.decode(pdf, allowInvalid: true);
    expect(pdfObjects.startsWith('%PDF-'), isTrue);
    expect(pdfObjects, contains('/FontFile2'));
    final renderedText = _extractPdfLiteralText(pdf);
    expect(renderedText, matches(RegExp(r'LBP\s*1,000,000')));
    expect(renderedText, matches(RegExp(r'\$\s*11\.17')));
  });
}
