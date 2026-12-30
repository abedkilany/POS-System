import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

int _indexOfBytes(List<int> bytes, List<int> needle, int start) {
  for (var index = start; index <= bytes.length - needle.length; index++) {
    var equal = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        equal = false;
        break;
      }
    }
    if (equal) return index;
  }
  return -1;
}

int _lastIndexOfBytes(List<int> bytes, List<int> needle, int before) {
  for (var index = before - needle.length; index >= 0; index--) {
    var equal = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[index + offset] != needle[offset]) {
        equal = false;
        break;
      }
    }
    if (equal) return index;
  }
  return -1;
}

String _utf16be(String hex) {
  final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  final units = <int>[];
  for (var index = 0; index + 3 < clean.length; index += 4) {
    units.add(int.parse(clean.substring(index, index + 4), radix: 16));
  }
  return String.fromCharCodes(units);
}

Map<String, String> _readToUnicodeMap(String cmap) {
  final result = <String, String>{};
  for (final section in RegExp(
    r'beginbfchar(.*?)endbfchar',
    dotAll: true,
  ).allMatches(cmap)) {
    for (final pair in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    ).allMatches(section.group(1)!)) {
      result[pair.group(1)!.toUpperCase()] = _utf16be(pair.group(2)!);
    }
  }
  for (final section in RegExp(
    r'beginbfrange(.*?)endbfrange',
    dotAll: true,
  ).allMatches(cmap)) {
    for (final range in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>',
    ).allMatches(section.group(1)!)) {
      final start = int.parse(range.group(1)!, radix: 16);
      final end = int.parse(range.group(2)!, radix: 16);
      final destination = int.parse(range.group(3)!, radix: 16);
      final sourceWidth = range.group(1)!.length;
      final destinationWidth = range.group(3)!.length;
      for (var offset = 0; start + offset <= end; offset++) {
        result[(start + offset).toRadixString(16).padLeft(sourceWidth, '0').toUpperCase()] =
            _utf16be((destination + offset)
                .toRadixString(16)
                .padLeft(destinationWidth, '0'));
      }
    }
    for (final range in RegExp(
      r'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*\[(.*?)\]',
      dotAll: true,
    ).allMatches(section.group(1)!)) {
      final start = int.parse(range.group(1)!, radix: 16);
      final sourceWidth = range.group(1)!.length;
      final destinations = RegExp(r'<([0-9A-Fa-f]+)>')
          .allMatches(range.group(3)!)
          .map((match) => match.group(1)!)
          .toList(growable: false);
      for (var offset = 0; offset < destinations.length; offset++) {
        result[(start + offset).toRadixString(16).padLeft(sourceWidth, '0').toUpperCase()] =
            _utf16be(destinations[offset]);
      }
    }
  }
  return result;
}

String _decodeHexText(String hex, Map<String, String> cmap) {
  final clean = hex.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
  if (cmap.isEmpty) {
    final bytes = <int>[];
    for (var index = 0; index + 1 < clean.length; index += 2) {
      bytes.add(int.parse(clean.substring(index, index + 2), radix: 16));
    }
    return latin1.decode(bytes, allowInvalid: true);
  }
  final widths = cmap.keys.map((key) => key.length).toSet().toList()..sort();
  final decoded = StringBuffer();
  var offset = 0;
  while (offset < clean.length) {
    var matched = false;
    for (final width in widths.reversed) {
      if (offset + width > clean.length) continue;
      final code = clean.substring(offset, offset + width);
      final value = cmap[code];
      if (value == null) continue;
      decoded.write(value);
      offset += width;
      matched = true;
      break;
    }
    if (!matched) offset += 2;
  }
  return decoded.toString();
}

String _decodePdfText(List<int> bytes) {
  const streamLf = <int>[115, 116, 114, 101, 97, 109, 10];
  const streamCrLf = <int>[115, 116, 114, 101, 97, 109, 13, 10];
  const dictionaryMarker = <int>[60, 60];
  final raw = latin1.decode(bytes, allowInvalid: true);
  final objectBodies = <String, String>{};
  final integerObjects = <String, int>{};
  for (final object in RegExp(
    r'(\d+)\s+\d+\s+obj\b(.*?)endobj',
    dotAll: true,
  ).allMatches(raw)) {
    final id = object.group(1)!;
    final body = object.group(2)!;
    objectBodies[id] = body;
    final integerBody = RegExp(r'^\s*(\d+)\s*$').firstMatch(body);
    if (integerBody != null) integerObjects[id] = int.parse(integerBody.group(1)!);
  }

  final streamByObject = <String, String>{};
  var cursor = 0;
  while (true) {
    final lfIndex = _indexOfBytes(bytes, streamLf, cursor);
    final crLfIndex = _indexOfBytes(bytes, streamCrLf, cursor);
    final streamIndex = lfIndex < 0
        ? crLfIndex
        : crLfIndex < 0
            ? lfIndex
            : (lfIndex < crLfIndex ? lfIndex : crLfIndex);
    if (streamIndex < 0) break;
    final streamMarkerLength = streamIndex == crLfIndex
        ? streamCrLf.length
        : streamLf.length;
    final dictionaryStart =
        _lastIndexOfBytes(bytes, dictionaryMarker, streamIndex);
    if (dictionaryStart < 0) {
      throw const FormatException('PDF stream dictionary is missing.');
    }
    final dictionary = latin1.decode(bytes.sublist(dictionaryStart, streamIndex));
    final lengthMatch = RegExp(
      r'/Length\s+(\d+)(?:\s+\d+\s+R)?\b',
    ).firstMatch(dictionary);
    if (lengthMatch == null) {
      throw const FormatException('PDF stream length is missing.');
    }
    final indirectLength = RegExp(
      r'/Length\s+(\d+)\s+\d+\s+R\b',
    ).firstMatch(dictionary);
    final length = indirectLength == null
        ? int.parse(lengthMatch.group(1)!)
        : integerObjects[indirectLength.group(1)] ??
            (throw const FormatException('Indirect PDF stream length is missing.'));
    final streamStart = streamIndex + streamMarkerLength;
    final streamEnd = streamStart + length;
    if (streamEnd > bytes.length) {
      throw const FormatException('PDF stream is truncated.');
    }
    final streamBytes = bytes.sublist(streamStart, streamEnd);
    final decoded = dictionary.contains('/FlateDecode')
        ? ZLibDecoder().convert(streamBytes)
        : streamBytes;
    final preceding = raw.substring(0, dictionaryStart);
    final objectMatch = RegExp(r'(\d+)\s+\d+\s+obj\s*$').firstMatch(preceding);
    if (objectMatch != null) {
      streamByObject[objectMatch.group(1)!] = latin1.decode(decoded, allowInvalid: true);
    }
    cursor = streamEnd;
  }

  final cmapByFontId = <String, Map<String, String>>{};
  for (final entry in objectBodies.entries) {
    final toUnicode = RegExp(r'/ToUnicode\s+(\d+)\s+\d+\s+R')
        .firstMatch(entry.value);
    if (toUnicode == null) continue;
    final cmapStream = streamByObject[toUnicode.group(1)];
    if (cmapStream != null) {
      cmapByFontId[entry.key] = _readToUnicodeMap(cmapStream);
    }
  }

  final fontMapByName = <String, Map<String, String>>{};
  final contentObjectIds = <String>{};
  for (final object in objectBodies.values) {
    for (final font in RegExp(r'/(F\w+)\s+(\d+)\s+\d+\s+R')
        .allMatches(object)) {
      final cmap = cmapByFontId[font.group(2)];
      if (cmap != null) fontMapByName[font.group(1)!] = cmap;
    }
  }
  for (final object in objectBodies.entries) {
    final body = object.value;
    if (!body.contains('/Type /Page')) continue;
    for (final content in RegExp(r'/Contents\s+(\d+)\s+\d+\s+R')
        .allMatches(body)) {
      contentObjectIds.add(content.group(1)!);
    }
  }

  final text = StringBuffer();
  for (final objectId in contentObjectIds) {
    final content = streamByObject[objectId];
    if (content == null) continue;
    var fontName = '';
    final tokens = RegExp(
      r'/(F\w+)\s+[\d.]+\s+Tf|<([0-9A-Fa-f]+)>\s*Tj|\(((?:\\.|[^\\)])*)\)\s*Tj|\[((?:.|\n)*?)\]\s*TJ',
      dotAll: true,
    ).allMatches(content);
    for (final token in tokens) {
      if (token.group(1) != null) {
        fontName = token.group(1)!;
      } else if (token.group(2) != null) {
        text.write(_decodeHexText(
          token.group(2)!,
          fontMapByName[fontName] ?? const <String, String>{},
        ));
      } else if (token.group(3) != null) {
        text.write(token.group(3)!
            .replaceAll(r'\(', '(')
            .replaceAll(r'\)', ')')
            .replaceAll(r'\\', '\\'));
      } else if (token.group(4) != null) {
        final array = token.group(4)!;
        for (final part in RegExp(r'<([0-9A-Fa-f]+)>|\(((?:\\.|[^\\)])*)\)')
            .allMatches(array)) {
          if (part.group(1) != null) {
            text.write(_decodeHexText(
              part.group(1)!,
              fontMapByName[fontName] ?? const <String, String>{},
            ));
          } else {
            text.write(part.group(2));
          }
        }
      }
      text.write(' ');
    }
  }
  return text.toString();
}

class _ExpenseDocumentPrintObserver extends PrintingPlatform {
  int calls = 0;
  bool accepted = true;
  Object? thrown;
  final outputs = <Uint8List>[];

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
    final failure = thrown;
    if (failure != null) throw failure;
    outputs.add(await onLayout(format));
    return accepted;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout dispatch is observed.');
}

Future<void> _pumpExpenses(WidgetTester tester, dynamic store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
    home: Scaffold(body: ExpensesPage(store: store)),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _finishStatementPrompts(WidgetTester tester) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  expect(find.text('Done'), findsOneWidget);
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  if (find.text('Expense account filter').evaluate().isNotEmpty) {
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-010 statement route emits a decoded report matching filtered expense rows and totals',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final now = DateTime.now();
      final expense = Expense(
        id: 't01c-exp010-statement-row',
        title: 'Expense statement semantic row',
        category: 'Rent',
        amount: 42.19,
        date: now,
        notes: 'T01C statement total fixture',
      );
      await store.commerce.addOrUpdateExpense(expense);
      await store.commerce.postExpense(expense.id, paidInCash: false);

      final observer = _ExpenseDocumentPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);
      await _pumpExpenses(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('print_expense_statement'),
      ));
      await _finishStatementPrompts(tester);

      expect(observer.calls, 1);
      expect(observer.outputs, hasLength(1));
      expect(String.fromCharCodes(observer.outputs.single.take(5)), '%PDF-');
      final decoded = _decodePdfText(observer.outputs.single);
      final decodedWithoutSpacing = decoded.replaceAll(RegExp(r'\s+'), '');
      expect(decoded, contains(expense.id));
      expect(decoded, contains(expense.title));
      final expectedAmount = formatUsdReferenceAmount(
        expense.amount,
        store.runtime.profile,
      ).replaceAll(RegExp(r'\s+'), '');
      expect(decodedWithoutSpacing, contains(expectedAmount));
      expect(
        latin1.decode(observer.outputs.single, allowInvalid: true),
        contains('/ToUnicode'),
      );

      final from = DateTime(now.year, now.month, now.day);
      final to = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
      final calculation = AccountStatementPdfService.calculateExpenseStatement(
        expenses: store.commerce.expenses,
        from: from,
        to: to,
        locale: const Locale('en'),
      );
      expect(calculation.lines.map((line) => line.reference), <String>[expense.id]);
      expect(calculation.totalDebit, 42.19);
      expect(calculation.totalCredit, 0);
      expect(calculation.closingBalance, 42.19);
    },
  );

  testWidgets(
    'EXP-011 individual expense page dispatch formats LBP and retains the same accepted intent across cache reload',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final expense = Expense(
        id: 't01c-exp011-individual',
        title: 'T01C imported rent',
        category: 'Rent',
        amount: 11.1734,
        originalAmount: 1000000,
        originalCurrency: 'LBP',
        date: DateTime.utc(2026, 12, 30),
        notes: 'Generated font amount check',
        status: 'Posted',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
      );
      await store.commerce.addOrUpdateExpense(expense);
      final persisted = store.commerce.expenses.singleWhere(
        (item) => item.id == expense.id,
      );
      final amounts = ExpensePdfService.calculateAmounts(
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(amounts.originalAmount, 1000000);
      expect(amounts.originalCurrency, 'LBP');
      expect(amounts.usdReferenceAmount, 11.1734);

      final observer = _ExpenseDocumentPrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);
      await _pumpExpenses(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.byTooltip(tr.text('print_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.calls, 1);
      final decoded = _decodePdfText(observer.outputs.single);
      final decodedWithoutSpacing = decoded.replaceAll(RegExp(r'\s+'), '');
      final expectedOriginal =
          amounts.formattedOriginalAmount.replaceAll(RegExp(r'\s+'), '');
      final expectedReference =
          amounts.formattedReferenceAmount.replaceAll(RegExp(r'\s+'), '');
      expect(decodedWithoutSpacing, contains(expectedOriginal));
      expect(decodedWithoutSpacing, contains(expectedReference));
      expect(decoded, contains('LBP'));
      expect(
        latin1.decode(observer.outputs.single, allowInvalid: true),
        contains('/ToUnicode'),
      );

      const requestId = 't01c-exp011-accepted-intent';
      final first = await ExpensePdfService.printExpenseWithIntent(
        requestId: requestId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(first, PrintDispatchOutcome.accepted);
      expect(observer.calls, 2);

      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      final replay = await ExpensePdfService.printExpenseWithIntent(
        requestId: requestId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(replay, PrintDispatchOutcome.accepted);
      expect(observer.calls, 2);

      observer.accepted = false;
      const retryId = 't01c-exp011-pre-dispatch-retry';
      final rejected = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(rejected, PrintDispatchOutcome.rejected);
      expect(observer.calls, 3);
      observer.accepted = true;
      final retry = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(retry, PrintDispatchOutcome.accepted);
      expect(observer.calls, 4);
      final replayAgain = await ExpensePdfService.printExpenseWithIntent(
        requestId: retryId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(replayAgain, PrintDispatchOutcome.accepted);
      expect(observer.calls, 4);

      observer.thrown = StateError('transport response was lost');
      const unknownId = 't01c-exp011-unknown-intent';
      final unknown = await ExpensePdfService.printExpenseWithIntent(
        requestId: unknownId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(unknown, PrintDispatchOutcome.unknown);
      expect(observer.calls, 5);
      observer.thrown = null;
      final unknownReplay = await ExpensePdfService.printExpenseWithIntent(
        requestId: unknownId,
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(unknownReplay, PrintDispatchOutcome.unknown);
      expect(observer.calls, 5);
      final freshReprint = await ExpensePdfService.printExpenseWithIntent(
        requestId: 't01c-exp011-explicit-new-intent',
        expense: persisted,
        profile: store.runtime.profile,
      );
      expect(freshReprint, PrintDispatchOutcome.accepted);
      expect(observer.calls, 6);
    },
  );

  test(
    'EXP-010 expense statement filters dates/statuses and decodes signed formatted totals from the output artifact',
    () async {
      final from = DateTime.utc(2026, 12, 1);
      final to = DateTime.utc(2026, 12, 31, 23, 59, 59);
      const profile = StoreProfile(
        name: 'EXP-010 filtered statement',
        phone: '',
        address: '',
        currency: 'USD',
        footerNote: '',
        defaultSaleInvoiceCurrency: 'USD',
      );
      final expenses = <Expense>[
        Expense(
          id: 'exp010-before-range',
          title: 'Before range',
          category: 'Rent',
          amount: 100,
          date: DateTime.utc(2026, 11, 30, 23, 59, 59),
          notes: '',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-in-range-posted',
          title: 'Included posting',
          category: 'Rent',
          amount: 42.19,
          date: DateTime.utc(2026, 12, 10, 10),
          notes: 'Expected debit',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-in-range-cancelled',
          title: 'Included reversal',
          category: 'Rent',
          amount: 5,
          date: DateTime.utc(2026, 12, 10, 11),
          notes: 'Expected credit',
          status: 'Cancelled',
        ),
        Expense(
          id: 'exp010-in-range-draft',
          title: 'Excluded draft',
          category: 'Rent',
          amount: 999,
          date: DateTime.utc(2026, 12, 11),
          notes: '',
          status: 'Draft',
        ),
        Expense(
          id: 'exp010-after-range',
          title: 'After range',
          category: 'Rent',
          amount: 200,
          date: DateTime.utc(2027, 1, 1),
          notes: '',
          status: 'Posted',
        ),
        Expense(
          id: 'exp010-deleted',
          title: 'Deleted record',
          category: 'Rent',
          amount: 8,
          date: DateTime.utc(2026, 12, 12),
          notes: '',
          status: 'Posted',
          deletedAt: DateTime.utc(2026, 12, 13),
        ),
      ];
      final calculation = AccountStatementPdfService.calculateExpenseStatement(
        expenses: expenses,
        from: from,
        to: to,
        locale: const Locale('en'),
      );
      expect(
        calculation.lines.map((line) => line.reference).toList(),
        <String>['exp010-in-range-posted', 'exp010-in-range-cancelled'],
      );
      expect(calculation.lines.map((line) => line.debit), <double>[42.19, 0]);
      expect(calculation.lines.map((line) => line.credit), <double>[0, 5]);
      expect(calculation.totalDebit, 42.19);
      expect(calculation.totalCredit, 5);
      expect(calculation.closingBalance, 37.19);

      final pdf = await AccountStatementPdfService.buildExpenseStatementPdf(
        expenses: expenses,
        from: from,
        to: to,
        profile: profile,
        accountName: 'EXP-010 filtered expense fixture',
      );
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      final decoded = _decodePdfText(pdf);
      final compact = decoded.replaceAll(RegExp(r'\s+'), '');
      expect(decoded, contains('exp010-in-range-posted'));
      expect(decoded, contains('exp010-in-range-cancelled'));
      expect(decoded, isNot(contains('exp010-before-range')));
      expect(decoded, isNot(contains('exp010-in-range-draft')));
      expect(decoded, isNot(contains('exp010-after-range')));
      expect(decoded, isNot(contains('exp010-deleted')));
      for (final amount in <double>[42.19, 5, 37.19]) {
        final formatted =
            formatUsdReferenceAmount(amount, profile).replaceAll(RegExp(r'\s+'), '');
        expect(compact, contains(formatted));
      }
    },
  );

  test(
    'EXP-010 statement retry remains NOT_RUN pending its unowned AccountStatementPdfService receipt boundary',
    () {
      final expensePage = File('lib/features/expenses/expenses_page_split_01.dart')
          .readAsStringSync();
      final statementActions =
          File('lib/features/accounts/account_statement_actions.dart')
              .readAsStringSync();
      expect(expensePage, contains('printExpenseStatementForPeriod('));
      expect(statementActions, contains('AccountStatementPdfService.printExpenseStatement('));
      expect(statementActions, contains('_newAccountStatementRequestId('));
      expect(statementActions, contains('_expenseStatementPrintIntents'));
    },
  );
}
