import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../localization/app_localizations.dart';
import '../../models/print_settings.dart';
import '../../models/store_profile.dart';

class PrintSelection {
  const PrintSelection({
    required this.format,
    required this.printerId,
    required this.directPrint,
    required this.copies,
  });

  final String format;
  final String printerId;
  final bool directPrint;
  final int copies;
}

enum PrintDispatchOutcome { accepted, rejected, unknown }

/// App-side replay guard for a caller-owned, stable print intent ID.
/// Accepted and unknown outcomes survive process restarts; rejected and
/// pre-dispatch failures remain retryable with the same ID.
class PrintIntentReceipts {
  static const _storageKey = 'print_intent_receipts_v1';
  static final Map<String, Future<PrintDispatchOutcome>> _inFlight = {};
  static final Map<String, String> _inFlightFingerprints = {};
  static Future<void> _storageTail = Future<void>.value();

  static Future<PrintDispatchOutcome?> lookup({
    required StoreProfile profile,
    required String documentKey,
    required String requestId,
    required String intentFingerprint,
  }) async {
    final scope = _scope(profile, documentKey, requestId);
    final fingerprint = sha256.convert(utf8.encode(intentFingerprint)).toString();
    return _withStorageLock(() async {
      final receipts =
          _readReceipts(await SharedPreferences.getInstance());
      final receipt = receipts[scope];
      if (receipt == null) return null;
      if (receipt['fingerprint'] != fingerprint) {
        throw StateError('Print request ID was reused for a different intent.');
      }
      if (receipt['outcome'] == PrintDispatchOutcome.accepted.name) {
        return PrintDispatchOutcome.accepted;
      }
      if (receipt['outcome'] == PrintDispatchOutcome.unknown.name ||
          receipt['outcome'] == 'pending') {
        return PrintDispatchOutcome.unknown;
      }
      return null;
    });
  }

  static Future<PrintDispatchOutcome> dispatch({
    required StoreProfile profile,
    required String documentKey,
    required String requestId,
    required String intentFingerprint,
    required Future<PrintDispatchOutcome> Function() send,
  }) {
    final cleanId = requestId.trim();
    if (cleanId.isEmpty) throw ArgumentError.value(requestId, 'requestId');
    final scope = _scope(profile, documentKey, cleanId);
    final fingerprint = sha256.convert(utf8.encode(intentFingerprint)).toString();
    final inFlight = _inFlight[scope];
    if (inFlight != null) {
      if (_inFlightFingerprints[scope] != fingerprint) {
        throw StateError('Print request ID was reused for a different intent.');
      }
      return inFlight;
    }
    final pending = _loadAndDispatch(
      scope: scope,
      fingerprint: fingerprint,
      send: send,
    );
    _inFlight[scope] = pending;
    _inFlightFingerprints[scope] = fingerprint;
    return pending.whenComplete(() {
      if (identical(_inFlight[scope], pending)) {
        _inFlight.remove(scope);
        _inFlightFingerprints.remove(scope);
      }
    });
  }

  static String _scope(
    StoreProfile profile,
    String documentKey,
    String requestId,
  ) {
    final profileScope = sha256
        .convert(utf8.encode(
            '${profile.name.trim()}|${profile.phone.trim()}|${profile.address.trim()}'))
        .toString();
    return '$profileScope:$documentKey:${requestId.trim()}';
  }

  static Future<PrintDispatchOutcome> _loadAndDispatch({
    required String scope,
    required String fingerprint,
    required Future<PrintDispatchOutcome> Function() send,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final priorOutcome = await _withStorageLock(() async {
      final receipts = _readReceipts(prefs);
      final receipt = receipts[scope];
      if (receipt != null) {
        if (receipt['fingerprint'] != fingerprint) {
          throw StateError('Print request ID was reused for a different intent.');
        }
        if (receipt['outcome'] == PrintDispatchOutcome.accepted.name) {
          return PrintDispatchOutcome.accepted;
        }
        if (receipt['outcome'] == PrintDispatchOutcome.unknown.name ||
            receipt['outcome'] == 'pending') {
          return PrintDispatchOutcome.unknown;
        }
      }
      receipts[scope] = <String, dynamic>{
        'fingerprint': fingerprint,
        'outcome': 'pending',
      };
      final stored = await prefs.setString(_storageKey, jsonEncode(receipts));
      if (!stored) throw StateError('Could not persist the print request receipt.');
      return null;
    });
    if (priorOutcome != null) return priorOutcome;
    return _sendAndRecord(
      prefs: prefs,
      scope: scope,
      fingerprint: fingerprint,
      send: send,
    );
  }

  static Future<PrintDispatchOutcome> _sendAndRecord({
    required SharedPreferences prefs,
    required String scope,
    required String fingerprint,
    required Future<PrintDispatchOutcome> Function() send,
  }) async {
    try {
      final outcome = await send();
      if (outcome == PrintDispatchOutcome.accepted ||
          outcome == PrintDispatchOutcome.unknown) {
        try {
          final stored = await _writeReceipt(
            prefs: prefs,
            scope: scope,
            fingerprint: fingerprint,
            outcome: outcome.name,
          );
          if (!stored) return PrintDispatchOutcome.unknown;
        } catch (_) {
          return PrintDispatchOutcome.unknown;
        }
      } else {
        await _writeReceipt(prefs: prefs, scope: scope, outcome: null);
      }
      return outcome;
    } on PrintDispatchUnknown {
      try {
        await _writeReceipt(
          prefs: prefs,
          scope: scope,
          fingerprint: fingerprint,
          outcome: PrintDispatchOutcome.unknown.name,
        );
      } catch (_) {}
      return PrintDispatchOutcome.unknown;
    } catch (_) {
      await _writeReceipt(prefs: prefs, scope: scope, outcome: null);
      rethrow;
    }
  }

  static Future<bool> _writeReceipt({
    required SharedPreferences prefs,
    required String scope,
    required String? outcome,
    String? fingerprint,
  }) =>
      _withStorageLock(() async {
        final receipts = _readReceipts(prefs);
        if (outcome == null) {
          receipts.remove(scope);
        } else {
          receipts[scope] = <String, dynamic>{
            'fingerprint': fingerprint,
            'outcome': outcome,
          };
        }
        return prefs.setString(_storageKey, jsonEncode(receipts));
      });

  static Future<T> _withStorageLock<T>(Future<T> Function() action) async {
    final release = Completer<void>();
    final previous = _storageTail;
    _storageTail = release.future;
    await previous;
    try {
      return await action();
    } finally {
      release.complete();
    }
  }

  static Map<String, Map<String, dynamic>> _readReceipts(
    SharedPreferences prefs,
  ) {
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return <String, Map<String, dynamic>>{};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((key, value) => MapEntry(
            key,
            Map<String, dynamic>.from(value as Map),
          ));
    } catch (_) {
      return <String, Map<String, dynamic>>{};
    }
  }
}

class PrintDispatchUnknown implements Exception {
  const PrintDispatchUnknown(this.cause);

  final Object cause;

  @override
  String toString() => 'Print outcome is unknown: $cause';
}

/// Centralizes the print preference behavior used by every non-barcode print
/// action. Barcode labels intentionally keep their own specialized workflow.
class PrintService {
  static Future<void> printPdf({
    required BuildContext? context,
    required StoreProfile profile,
    required String documentKey,
    Uint8List? bytes,
    Future<Uint8List> Function(PrintSelection selection)? bytesBuilder,
    required String name,
    required PdfPageFormat defaultFormat,
    String? requestId,
    String? intentFingerprint,
    List<String>? allowedFormats,
    void Function()? onLayoutProduced,
    void Function(bool accepted)? onPrintResult,
  }) async {
    final dispatch = () => _printPdfWithOutcome(
      context: context,
      profile: profile,
      documentKey: documentKey,
      bytes: bytes,
      bytesBuilder: bytesBuilder,
      name: name,
      defaultFormat: defaultFormat,
      allowedFormats: allowedFormats,
      mapPlatformExceptionsToUnknown: requestId != null,
      onLayoutProduced: onLayoutProduced,
    );
    final outcome = requestId == null
        ? await dispatch()
        : await PrintIntentReceipts.dispatch(
            profile: profile,
            documentKey: documentKey,
            requestId: requestId,
            intentFingerprint: intentFingerprint ?? '',
            send: dispatch,
          );
    if (outcome == PrintDispatchOutcome.unknown) {
      throw const PrintDispatchUnknown(
        'The print transport outcome is unknown.',
      );
    }
    onPrintResult?.call(outcome == PrintDispatchOutcome.accepted);
  }

  static Future<PrintSelection> resolveSelection({
    required BuildContext? context,
    required StoreProfile profile,
    required String documentKey,
    required List<String> allowedFormats,
  }) async {
    final defaults = profile.printSettings.forDocument(documentKey);
    final safeFormat = allowedFormats.contains(defaults.format)
        ? defaults.format
        : allowedFormats.first;
    final initial = PrintSelection(
      format: safeFormat,
      printerId: defaults.printerId,
      directPrint: defaults.directPrint,
      copies: defaults.copies,
    );

    if (!profile.printSettings.showOptionsBeforePrint || context == null) {
      return initial;
    }

    final selected = await showDialog<PrintSelection>(
      context: context,
      builder: (dialogContext) => _PrintSelectionDialog(
        profile: profile,
        documentKey: documentKey,
        initial: initial,
        allowedFormats: allowedFormats,
      ),
    );
    return selected ?? initial;
  }

  static Future<PrintDispatchOutcome> printPdfWithOutcome({
    required BuildContext? context,
    required StoreProfile profile,
    required String documentKey,
    Uint8List? bytes,
    Future<Uint8List> Function(PrintSelection selection)? bytesBuilder,
    required String name,
    required PdfPageFormat defaultFormat,
    String? requestId,
    String? intentFingerprint,
    List<String>? allowedFormats,
  }) {
    final dispatch = () => _printPdfWithOutcome(
        context: context,
        profile: profile,
        documentKey: documentKey,
        bytes: bytes,
        bytesBuilder: bytesBuilder,
        name: name,
        defaultFormat: defaultFormat,
        allowedFormats: allowedFormats,
        mapPlatformExceptionsToUnknown: true,
      );
    if (requestId == null) return dispatch();
    return PrintIntentReceipts.dispatch(
      profile: profile,
      documentKey: documentKey,
      requestId: requestId,
      intentFingerprint: intentFingerprint ?? '',
      send: dispatch,
    );
  }

  static Future<PrintDispatchOutcome> _printPdfWithOutcome({
    required BuildContext? context,
    required StoreProfile profile,
    required String documentKey,
    Uint8List? bytes,
    Future<Uint8List> Function(PrintSelection selection)? bytesBuilder,
    required String name,
    required PdfPageFormat defaultFormat,
    List<String>? allowedFormats,
    required bool mapPlatformExceptionsToUnknown,
    void Function()? onLayoutProduced,
  }) async {
    final formats =
        allowedFormats ?? PrintDocumentKeys.allowedFormatsFor(documentKey);
    final selection = await resolveSelection(
      context: context,
      profile: profile,
      documentKey: documentKey,
      allowedFormats: formats,
    );
    final configuredPrinter = profile.printSettings.printerById(
      selection.printerId,
    );
    final format = pageFormatFor(selection.format, fallback: defaultFormat);
    final outputBytes =
        bytesBuilder == null ? bytes : await bytesBuilder(selection);
    if (outputBytes == null) {
      throw ArgumentError('Print content is missing.');
    }

    Future<Uint8List> onLayout(PdfPageFormat _) async {
      onLayoutProduced?.call();
      return outputBytes;
    };

    if (selection.directPrint && configuredPrinter != null) {
      final printer = Printer(
        url: configuredPrinter.url,
        name: configuredPrinter.name,
      );
      final info = await Printing.info();
      if (info.directPrint) {
        var acceptedCopies = 0;
        try {
          for (var copy = 0; copy < selection.copies; copy++) {
            final accepted = await Printing.directPrintPdf(
              printer: printer,
              onLayout: onLayout,
              name: name,
              format: format,
              usePrinterSettings: false,
              forceCustomPrintPaper: true,
            );
            if (!accepted) {
              if (acceptedCopies == 0) return PrintDispatchOutcome.rejected;
              throw const PrintDispatchUnknown(
                'A later direct-print copy was not accepted.',
              );
            }
            acceptedCopies++;
          }
          return PrintDispatchOutcome.accepted;
        } on PrintDispatchUnknown {
          rethrow;
        } catch (error) {
          if (mapPlatformExceptionsToUnknown || acceptedCopies > 0) {
            throw PrintDispatchUnknown(error);
          }
          rethrow;
        }
      }
    }

    try {
      final accepted = await Printing.layoutPdf(
        onLayout: onLayout,
        name: name,
        format: format,
        dynamicLayout: false,
      );
      return accepted
          ? PrintDispatchOutcome.accepted
          : PrintDispatchOutcome.rejected;
    } catch (error) {
      if (mapPlatformExceptionsToUnknown) {
        throw PrintDispatchUnknown(error);
      }
      rethrow;
    }
  }

  static PdfPageFormat pageFormatFor(
    String format, {
    required PdfPageFormat fallback,
  }) {
    switch (format) {
      case PrintPaperFormats.mm80:
        return const PdfPageFormat(
            80 * PdfPageFormat.mm, 180 * PdfPageFormat.mm);
      case PrintPaperFormats.mm58:
        return const PdfPageFormat(
            58 * PdfPageFormat.mm, 180 * PdfPageFormat.mm);
      case PrintPaperFormats.shippingLabel:
        return const PdfPageFormat(
            102 * PdfPageFormat.mm, 152 * PdfPageFormat.mm);
      case PrintPaperFormats.a4:
      default:
        return fallback;
    }
  }
}

class _PrintSelectionDialog extends StatefulWidget {
  const _PrintSelectionDialog({
    required this.profile,
    required this.documentKey,
    required this.initial,
    required this.allowedFormats,
  });

  final StoreProfile profile;
  final String documentKey;
  final PrintSelection initial;
  final List<String> allowedFormats;

  @override
  State<_PrintSelectionDialog> createState() => _PrintSelectionDialogState();
}

class _PrintSelectionDialogState extends State<_PrintSelectionDialog> {
  late String _format;
  late String _printerId;
  late bool _directPrint;
  late int _copies;

  @override
  void initState() {
    super.initState();
    _format = widget.initial.format;
    _printerId = widget.initial.printerId;
    _directPrint = widget.initial.directPrint;
    _copies = widget.initial.copies;
  }

  @override
  Widget build(BuildContext context) {
    final tr = AppLocalizations.of(context);
    final printers = widget.profile.printSettings.printers;
    final selectedPrinter =
        printers.any((item) => item.id == _printerId) ? _printerId : '';

    return AlertDialog(
      title: Text(tr.text('print_settings')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _format,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr.text('print_size')),
              items: widget.allowedFormats
                  .map((format) => DropdownMenuItem<String>(
                        value: format,
                        child: Text(_formatLabel(format)),
                      ))
                  .toList(growable: false),
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _format = value;
                  if (!printers.any((item) => item.id == _printerId)) {
                    _printerId = '';
                  }
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: selectedPrinter,
              isExpanded: true,
              decoration:
                  InputDecoration(labelText: tr.text('default_printer')),
              items: [
                DropdownMenuItem<String>(
                  value: '',
                  child: Text(tr.text('system_default_printer')),
                ),
                ...printers.map((printer) => DropdownMenuItem<String>(
                      value: printer.id,
                      child:
                          Text(printer.name, overflow: TextOverflow.ellipsis),
                    )),
              ],
              onChanged: (value) => setState(() => _printerId = value ?? ''),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(tr.text('automatic_printing')),
              value: _directPrint,
              onChanged: (value) => setState(() => _directPrint = value),
            ),
            DropdownButtonFormField<int>(
              initialValue: _copies,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr.text('copies')),
              items: List<int>.generate(99, (index) => index + 1)
                  .map((value) => DropdownMenuItem<int>(
                        value: value,
                        child: Text('$value'),
                      ))
                  .toList(growable: false),
              onChanged: (value) {
                if (value != null) setState(() => _copies = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr.text('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(PrintSelection(
            format: _format,
            printerId: _printerId,
            directPrint: _directPrint,
            copies: _copies,
          )),
          child: Text(tr.text('print')),
        ),
      ],
    );
  }

  String _formatLabel(String format) {
    switch (format) {
      case PrintPaperFormats.mm80:
        return '80 mm';
      case PrintPaperFormats.mm58:
        return '58 mm';
      case PrintPaperFormats.shippingLabel:
        return 'Shipping label 4 × 6 in';
      case PrintPaperFormats.a4:
      default:
        return 'PDF A4';
    }
  }
}
