import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting report and journal routes are denied without accounting view permission',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-report-reader-without-accounting-view';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 restricted report reader',
          username: actorId,
          roleId: 'm01-w2-report-reader-without-accounting-view-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 restricted report reader',
        permissions: const <AppPermission>{},
        rememberLogin: false,
      );
      expect(store.security.canViewAccounting, isFalse);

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

      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(tr.text('income_statement')), findsNothing);
      expect(find.text(tr.text('journal_entries')), findsNothing);
      expect(find.text(tr.text('manufacturing_waste')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'accounting report custom date range is bounded to supported calendar dates',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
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
      final rangeSelector = find.byType(DropdownButton).first;
      await tester.tap(rangeSelector);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom range').last);
      await tester.pumpAndSettle();

      final picker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(picker.firstDate, DateTime(2000));
      expect(picker.lastDate, DateTime(DateTime.now().year + 5, 12, 31));
      final initialRange = picker.initialDateRange;
      expect(initialRange, isNotNull);
      expect(initialRange!.start.isBefore(picker.firstDate), isFalse);
      expect(initialRange.end.isAfter(picker.lastDate), isFalse);
    },
  );
}
