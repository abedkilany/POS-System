import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _ConcurrentExpensePrintObserver extends PrintingPlatform {
  int calls = 0;
  final outputs = <Uint8List>[];
  Completer<void>? barrier;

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
    calls += 1;
    final held = barrier;
    if (held != null) await held.future;
    outputs.add(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only expense print dispatch is observed.');
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: ExpensesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-EXP011-CONCURRENCY: overlapping expense print intents preserve the persisted expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(Expense(
          id: 'm01-w3-exp011-concurrent-print',
          title: 'W3 Concurrent Print Fixture',
          category: 'Office',
          amount: 12.5,
          originalAmount: 12.5,
          originalCurrency: 'USD',
          date: DateTime(2026, 2, 11),
          notes: 'concurrent expense print fixture',
          status: 'Posted',
        ));
        const permissions = <String>{AppPermission.expensesView};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-exp011-concurrent-viewer',
            fullName: 'W3 Concurrent Expense Viewer',
            username: 'm01-w3-exp011-concurrent-viewer',
            roleId: 'm01-w3-exp011-concurrent-viewer',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'W3 Concurrent Expense Viewer',
          permissions: permissions,
          rememberLogin: false,
        );
        return ready;
      }))!;

      final database = SqliteMigrationManager.database!;
      final before = await tester.runAsync(() async => database.customSelect(
            'SELECT title, category, amount, original_amount, status '
            'FROM expenses WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w3-exp011-concurrent-print'),
            ],
          ).getSingle());
      expect(before!.read<double>('amount'), 12.5);

      final observer = _ConcurrentExpensePrintObserver();
      final previous = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previous);

      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final printButton = find.byTooltip(tr.text('print_expense'));
      expect(printButton, findsOneWidget);

      observer.barrier = Completer<void>();
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(printButton);
      await tester.pump(const Duration(milliseconds: 100));
      expect(observer.calls, 2);
      observer.barrier!.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(observer.outputs, hasLength(2));
      for (final output in observer.outputs) {
        expect(String.fromCharCodes(output), startsWith('%PDF-'));
        expect(output.length, greaterThan(400));
      }
      final after = await tester.runAsync(() async => database.customSelect(
            'SELECT title, category, amount, original_amount, status '
            'FROM expenses WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>('m01-w3-exp011-concurrent-print'),
            ],
          ).getSingle());
      expect(after!.data, before.data);
      expect(tester.takeException(), isNull);
    },
  );
}
