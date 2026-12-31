// T02 targeted integration: 8408be44f5c34973da3a7de1af59a665ab1f8534
// Original witness: test/runtime_audit_t01c_m01_w2_accounting_report_permission_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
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
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _AccountingReportPrintObserver extends PrintingPlatform {
  int calls = 0;
  String? name;
  Uint8List? document;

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
    this.name = name;
    document = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only accounting report print dispatch is observed.');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);



  testWidgets(
    'AUD-T01C-M01-W2-RPT019-PERM accounting view user can print the selected report',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final salesAccount =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(JournalEntryDraft(
        entryDate: DateTime.now(),
        referenceType: 'm01_w2_rpt019_print_calculation',
        referenceId: 'm01-w2-rpt019-print-calculation',
        referenceNo: 'M01-W2-RPT019-PRINT-CALC',
        description: 'M01 W2 printed trial balance calculation fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: cashAccount, debit: 44, credit: 0),
          JournalLineDraft(accountId: salesAccount, debit: 0, credit: 44),
        ],
      ));
      const actorId = 'm01-w2-accounting-view-only-print-user';
      const grants = <AppPermission>{AppPermission.accountingView};
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 accounting view only',
          username: actorId,
          roleId: 'm01-w2-accounting-view-only-print-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 accounting view only',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);
      final observer = _AccountingReportPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Financial reports').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      expect(
        find.text(formatUsdReferenceAmount(44, store.runtime.profile)),
        findsWidgets,
      );
      final printButton = find.byTooltip(tr.text('print'));
      expect(printButton, findsOneWidget);
      await tester.tap(printButton);
      await tester.pumpAndSettle();

      expect(observer.calls, 1);
      expect(observer.name, tr.text('trial_balance'));
      expect(String.fromCharCodes(observer.document!), startsWith('%PDF-'));
    },
  );




}
