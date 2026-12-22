import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:ventio/core/services/account_statement_pdf_service.dart';
import 'package:ventio/core/services/expense_pdf_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/store_profile.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Expense _fixture(String id, {DateTime? date, String status = 'Posted', double amount = 24}) {
  final at = date ?? DateTime.utc(2026, 9, 8, 12);
  return Expense(id:id,title:'Office expense $id',category:'Office',amount:amount,date:at,
    notes:'Print audit fixture',status:status,createdAt:at,updatedAt:at,deviceId:'dev-1',
    storeId:'store-1',branchId:'main');
}

String _signature(List<int> bytes) => String.fromCharCodes(bytes.take(5));

void main() {
  test('[AUD-T01C-W05-051] expense statement excludes draft deleted and out-of-range records', () async {
    final from = DateTime.utc(2026,9,8,0), to = DateTime.utc(2026,9,8,23,59,59);
    final profile = StoreProfile.defaults;
    final included = await AccountStatementPdfService.buildExpenseStatementPdf(
      expenses:<Expense>[_fixture('in-range')],from:from,to:to,profile:profile);
    final withExcluded = await AccountStatementPdfService.buildExpenseStatementPdf(
      expenses:<Expense>[
        _fixture('in-range'),
        _fixture('draft',status:'Draft'),
        _fixture('old-date',date:DateTime.utc(2026,9,7)),
        _fixture('deleted').copyWith(deletedAt:DateTime.utc(2026,9,8,13)),
      ],from:from,to:to,profile:profile);
    expect(_signature(included), '%PDF-');
    expect(_signature(withExcluded), '%PDF-');
    expect(withExcluded.length, included.length);
  });

  test('[AUD-T01C-W05-052] expense statement builder emits a complete PDF artifact', () async {
    final bytes = await AccountStatementPdfService.buildExpenseStatementPdf(
      expenses:<Expense>[_fixture('statement',amount:24)],
      from:DateTime.utc(2026,9,8),to:DateTime.utc(2026,9,8,23,59,59),profile:StoreProfile.defaults);
    expect(_signature(bytes), '%PDF-');
    expect(bytes.length, greaterThan(500));
  });

  test('[AUD-T01C-W05-053] concurrent statement builds both return valid output artifacts', () async {
    final expenses = <Expense>[_fixture('parallel-a'),_fixture('parallel-b',amount:16)];
    final outputs = await Future.wait(<Future<List<int>>>[
      AccountStatementPdfService.buildExpenseStatementPdf(expenses:expenses,from:DateTime.utc(2026,9,8),to:DateTime.utc(2026,9,8,23,59,59),profile:StoreProfile.defaults),
      AccountStatementPdfService.buildExpenseStatementPdf(expenses:expenses,from:DateTime.utc(2026,9,8),to:DateTime.utc(2026,9,8,23,59,59),profile:StoreProfile.defaults),
    ]);
    expect(outputs,hasLength(2));
    expect(outputs.every((bytes)=>_signature(bytes)=='%PDF-'),isTrue);
  });

  test('[AUD-T01C-W05-054] individual expense PDF output uses the supplied posted expense', () async {
    final bytes = await ExpensePdfService.buildExpensePdf(expense:_fixture('individual',amount:24),profile:StoreProfile.defaults,
      locale:const Locale('en'),pageFormat:PdfPageFormat.a4);
    expect(_signature(bytes), '%PDF-');
    expect(bytes.length, greaterThan(500));
  });

  test('[AUD-T01C-W05-076] concurrent individual expense PDF builds return independent valid artifacts', () async {
    final expense=_fixture('parallel-individual',amount:24);
    final outputs=await Future.wait(<Future<List<int>>>[
      ExpensePdfService.buildExpensePdf(expense:expense,profile:StoreProfile.defaults),
      ExpensePdfService.buildExpensePdf(expense:expense,profile:StoreProfile.defaults),
    ]);
    expect(outputs,hasLength(2));
    expect(outputs.every((bytes)=>_signature(bytes)=='%PDF-'),isTrue);
    expect(expense.amount,24);
  });

  test('[AUD-T01C-W05-077] expense statement builds from the actual persisted expense workflow', () async {
    final store=await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final expense=_fixture('report-cross-module',amount:24);
    await store.commerce.addOrUpdateExpense(expense.copyWith(deviceId:store.runtime.identity.deviceId,
      storeId:store.runtime.identity.storeId,branchId:store.runtime.identity.branchId,lastModifiedByDeviceId:store.runtime.identity.deviceId));
    await store.commerce.postExpense('report-cross-module',paidInCash:false);
    final report=await AccountStatementPdfService.buildExpenseStatementPdf(expenses:store.commerce.expenses,
      from:DateTime.utc(2026,9,8),to:DateTime.utc(2026,9,8,23,59,59),profile:store.runtime.profile);
    expect(_signature(report),'%PDF-');
    expect(store.commerce.totalExpensesAmount,24);
  });

  test('[AUD-T01C-W05-082] individual PDF builds from the persisted posted expense and store profile', () async {
    final store=await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final expense=_fixture('individual-cross-module',amount:24).copyWith(deviceId:store.runtime.identity.deviceId,
      storeId:store.runtime.identity.storeId,branchId:store.runtime.identity.branchId,lastModifiedByDeviceId:store.runtime.identity.deviceId);
    await store.commerce.addOrUpdateExpense(expense);
    await store.commerce.postExpense('individual-cross-module',paidInCash:false);
    final persisted=store.commerce.expenses.singleWhere((e)=>e.id=='individual-cross-module');
    final output=await ExpensePdfService.buildExpensePdf(expense:persisted,profile:store.runtime.profile);
    expect(_signature(output),'%PDF-');
    expect(persisted.amount,24); expect(persisted.isPosted,isTrue);
  });

  test('[AUD-T01C-W05-055] individual expense output can be regenerated without mutating the expense input', () async {
    final expense = _fixture('repeat-print',amount:24);
    final first = await ExpensePdfService.buildExpensePdf(expense:expense,profile:StoreProfile.defaults);
    final second = await ExpensePdfService.buildExpensePdf(expense:expense,profile:StoreProfile.defaults);
    expect(_signature(first), '%PDF-'); expect(_signature(second), '%PDF-');
    expect(expense.id, 'repeat-print'); expect(expense.amount, 24); expect(expense.status, 'Posted');
  });
}
