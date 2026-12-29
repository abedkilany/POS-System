import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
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
    if (lengthMatch == null) {
      throw const FormatException('PDF stream length is missing.');
    }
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

class _CapturePrintingPlatform extends PrintingPlatform {
  Uint8List? output;
  String? name;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    this.name = name;
    output = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sales invoice print layout renders fixture line and total amounts', () async {
    final sale = Sale(
      id: 'r17-sal013-calculation',
      invoiceNo: 'R17-CALC-01',
      customerName: 'Calculation Customer',
      date: DateTime(2026, 2, 3, 10),
      status: 'Paid',
      discount: 3.25,
      items: const <SaleItem>[
        SaleItem(productId: 'r17-calc-coffee', productName: 'Fixture Coffee', quantity: 2, unitPrice: 10),
        SaleItem(productId: 'r17-calc-tea', productName: 'Fixture Tea', quantity: 3, unitPrice: 4.5),
      ],
    );
    expect(sale.subtotal, 33.5);
    expect(sale.total, 30.25);

    final platform = _CapturePrintingPlatform();
    final originalPlatform = PrintingPlatform.instance;
    PrintingPlatform.instance = platform;
    try {
      await InvoicePdfService.printInvoice(
        context: null,
        sale: sale,
        profile: StoreProfile.defaults,
      );
    } finally {
      PrintingPlatform.instance = originalPlatform;
    }

    expect(platform.name, 'R17-CALC-01');
    final bytes = platform.output;
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(5)), '%PDF-');
    final renderedText = _extractPdfLiteralText(bytes);
    for (final amount in <String>[
      r'$ 20.00',
      r'$ 13.50',
      r'$ 33.50',
      r'$ 3.25',
      r'$ 30.25',
    ]) {
      expect(renderedText, contains(amount), reason: amount);
    }
  });
}
