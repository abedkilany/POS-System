import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';

/// Captures the bytes handed to the print platform by the tested caller.
class RuntimeAuditPrintObserver extends PrintingPlatform {
  final outputs = <Uint8List>[];
  int calls = 0;
  bool reject = false;
  bool loseResponse = false;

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
    calls++;
    if (reject) return false;
    outputs.add(await onLayout(format));
    if (loseResponse) throw StateError('The print response was lost');
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only print layout is observed by this fixture.');
}
