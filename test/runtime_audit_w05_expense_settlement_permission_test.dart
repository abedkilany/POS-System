import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';
import 'app_store_workflow_test.dart' as cashFixture;
import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child)=>MaterialApp(locale:const Locale('en'),localizationsDelegates:const [
  AppLocalizations.delegate,GlobalMaterialLocalizations.delegate,GlobalWidgetsLocalizations.delegate,GlobalCupertinoLocalizations.delegate],
  supportedLocales:const [Locale('en'),Locale('ar')],home:Scaffold(body:child));

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);
  testWidgets('[AUD-T01C-W05-075] expense settlement action requires expense permission', (tester) async {
    tester.view.physicalSize=const Size(1400,1000); tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    final AppStore store=await support.readyPhase5SqliteStore();
    await cashFixture.seedOpenCashDrawerForStore(store);
    final at=DateTime.utc(2026,9,10,12);
    await store.commerce.addOrUpdateExpense(Expense(id:'w05-settle-permission',title:'Approved expense',category:'Office',amount:80,
      date:at,notes:'permission fixture',status:'Draft',createdAt:at,updatedAt:at,deviceId:store.runtime.identity.deviceId,
      storeId:store.runtime.identity.storeId,branchId:store.runtime.identity.branchId));
    await store.commerce.postExpense('w05-settle-permission',paidInCash:false);
    await tester.pumpWidget(_wrap(CashPage(store:store))); await tester.pumpAndSettle(const Duration(milliseconds:100));
    var action=tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton,'Expenses'));
    expect(action.onPressed,isNotNull);
    final actor=store.security.activeUser!;
    await store.security.applySessionUser(activeUser:actor.copyWith(deniedPermissions:<String>{AppPermission.expensesManage}),
      currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
    await tester.pumpAndSettle(const Duration(milliseconds:100));
    action=tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton,'Expenses'));
    expect(action.onPressed,isNull);
    expect(await AccountingService.readOutstandingCreditExpenseBalances(),containsPair('w05-settle-permission',80));
    expect(tester.takeException(),isNull);
  });
}
