import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setW1TaxViewer(AppStore store) async {
  const grants = {AppPermission.accountingView};
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w1-tax-viewer',
      fullName: 'M01 W1 tax viewer',
      username: 'm01-w1-tax-viewer',
      roleId: 'm01-w1-tax-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 tax report viewer',
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountW1TaxPage(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: Scaffold(
      body: AccountingPage(
        key: ValueKey(store.security.activeUser?.id),
        store: store,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'tax report reconciles persisted sales and purchase tax movements',
    () async {
      await support.readyPhase5SqliteStore();
      const referenceId = 'm01-w1-tax-report-physical-read';
      final from = DateTime.utc(2041, 8, 3);
      final to = DateTime.utc(2041, 8, 3, 23, 59, 59);
      final cashId = await AccountingService.resolveAccountRole('cash');
      final salesTaxId =
          await AccountingService.resolveAccountRole('sales_tax');
      final purchaseTaxId =
          await AccountingService.resolveAccountRole('purchase_tax');
      final payableId =
          await AccountingService.resolveAccountRole('tax_payable');

      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: from.add(const Duration(hours: 9)),
          referenceType: 'm01_w1_tax_report_fixture',
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'M01 W1 tax report fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cashId, debit: 22, credit: 0),
            JournalLineDraft(accountId: purchaseTaxId, debit: 4, credit: 0),
            JournalLineDraft(accountId: salesTaxId, debit: 0, credit: 15),
            JournalLineDraft(accountId: payableId, debit: 0, credit: 11),
          ],
        ),
      );

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT jl.account_id, jl.debit, jl.credit '
        'FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.reference_type = 'm01_w1_tax_report_fixture' "
        'AND je.reference_id = ? AND je.deleted_at = \'\' '
        'ORDER BY jl.account_id',
        variables: <Variable<Object>>[Variable<String>(referenceId)],
      ).get();
      expect(persisted, hasLength(4));
      expect(
        persisted.map((row) => row.read<String>('account_id')).toSet(),
        <String>{cashId, salesTaxId, purchaseTaxId, payableId},
      );
      expect(
        persisted.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('debit'),
        ),
        26,
      );
      expect(
        persisted.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('credit'),
        ),
        26,
      );

      final report = await AccountingService.taxReport(from: from, to: to);
      expect(report.outputTax, 15);
      expect(report.inputTax, 4);
      expect(report.netTaxPayable, 11);
      expect(report.payableAccountMovement, 11);
    },
  );

  testWidgets(
    'accounting viewer can open the tax report without posting controls',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setW1TaxViewer(ready);
        return ready;
      }))!;

      await _mountW1TaxPage(tester, store);
      final reportsTab = find.widgetWithText(Tab, 'Financial reports');
      expect(reportsTab, findsOneWidget);
      await tester.tap(reportsTab);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final taxTab = find.widgetWithText(Tab, tr.text('tax_report'));
      expect(taxTab, findsOneWidget);
      await tester.tap(taxTab);
      await tester.pumpAndSettle();

      expect(find.text(tr.text('tax_report')), findsWidgets);
      expect(find.text(tr.text('output_sales_tax')), findsOneWidget);
      expect(find.text(tr.text('input_purchase_tax')), findsOneWidget);
      expect(find.text(tr.text('net_tax_payable')), findsOneWidget);
      expect(find.text(tr.text('tax_payable_account_movement')), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);
    },
  );
}
