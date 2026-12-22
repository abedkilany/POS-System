import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child)=>MaterialApp(locale:const Locale('en'),localizationsDelegates:const [
  AppLocalizations.delegate,GlobalMaterialLocalizations.delegate,GlobalWidgetsLocalizations.delegate,GlobalCupertinoLocalizations.delegate],
  supportedLocales:const [Locale('en'),Locale('ar')],home:Scaffold(body:child));

Future<void> _viewOnly(AppStore store,{bool denied=false}) async {
  final blocked=<String>{AppPermission.expensesManage,...(denied?<String>{AppPermission.expensesView}:const <String>{})};
  await store.security.applySessionUser(activeUser:store.security.activeUser!.copyWith(deniedPermissions:blocked),
    currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('[AUD-T01C-W05-083] expense statement print action follows expense view permission', (tester) async {
    final store=await support.readyPhase5SqliteStore();
    await _viewOnly(store);
    await tester.pumpWidget(_wrap(ExpensesPage(store:store)));
    await tester.pumpAndSettle(const Duration(milliseconds:100));
    final statement=find.text('Print Expense Statement');
    expect(statement,findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.ancestor(of:statement,matching:find.byType(OutlinedButton))).onPressed,isNotNull);
    await _viewOnly(store,denied:true);
    await tester.pumpAndSettle(const Duration(milliseconds:100));
    expect(find.text('Print Expense Statement'),findsNothing);
  });

  testWidgets('[AUD-T01C-W05-084] individual expense print action is available to expense viewers', (tester) async {
    final store=await support.readyPhase5SqliteStore();
    final at=DateTime.utc(2026,9,10,12);
    await store.commerce.addOrUpdateExpense(Expense(id:'w05-individual-permission',title:'Visible expense',category:'Office',amount:24,
      date:at,notes:'permission fixture',status:'Draft',createdAt:at,updatedAt:at,deviceId:store.runtime.identity.deviceId,
      storeId:store.runtime.identity.storeId,branchId:store.runtime.identity.branchId));
    await _viewOnly(store);
    await tester.pumpWidget(_wrap(ExpensesPage(store:store)));
    await tester.pumpAndSettle(const Duration(milliseconds:100));
    expect(find.byTooltip('Print Expense'),findsOneWidget);
    await _viewOnly(store,denied:true);
    await tester.pumpAndSettle(const Duration(milliseconds:100));
    expect(find.byTooltip('Print Expense'),findsNothing);
  });
}
