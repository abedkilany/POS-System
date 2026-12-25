import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setAccountingAccess(AppStore store, bool canView) async {
  final grants = <AppPermission>{
    if (canView) AppPermission.accountingView,
  };
  final id = canView ? 'm01-w2-aging-viewer' : 'm01-w2-no-accounting-access';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: 'm01-w2-aging-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W2 aging access fixture',
    permissions: grants,
    rememberLogin: false,
  );
  expect(store.security.canViewAccounting, canView);
}

Future<AppLocalizations> _mountAccountingPage(
  WidgetTester tester,
  AppStore store,
) async {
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
  return AppLocalizations.of(tester.element(find.byType(AccountingPage)));
}

Future<void> _tapTab(WidgetTester tester, String label) async {
  final tab = find.widgetWithText(Tab, label);
  expect(tab, findsOneWidget);
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'supplier aging is visible to an accounting viewer and denied without accounting access',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setAccountingAccess(ready, false);
        return ready;
      }))!;
      var tr = await _mountAccountingPage(tester, store);

      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(tr.text('supplier_aging')), findsNothing);
      expect(find.byType(Tab), findsNothing);

      await tester.runAsync(() => _setAccountingAccess(store, true));
      tr = await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isTrue);

      await _tapTab(tester, tr.text('aging_reports'));
      expect(find.text(tr.text('supplier_aging_subtitle')), findsOneWidget);
      expect(find.text(tr.text('supplier_aging')), findsOneWidget);

      await _tapTab(tester, 'Financial reports');
      final rangeSelector = find.byType(DropdownButton).first;
      await tester.tap(rangeSelector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom range').last);
      await tester.pumpAndSettle();
      final reportRangePicker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(reportRangePicker.firstDate, DateTime(2000));
      expect(
        reportRangePicker.lastDate,
        DateTime(DateTime.now().year + 5, 12, 31),
      );
    },
  );
}
