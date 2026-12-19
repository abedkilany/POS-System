import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/accounting_account.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'chart of accounts displays inactive children indented and searchable',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final parent = await AccountingService.createAccount(
        code: '9987',
        name: 'Audit chart parent',
        type: 'expense',
        normalBalance: 'debit',
        isPostable: false,
      );
      final child = await AccountingService.createAccount(
        code: '9988',
        name: 'Audit chart child',
        type: 'expense',
        normalBalance: 'debit',
        parentId: parent.id,
      );
      await AccountingService.setAccountActive(
        accountId: child.id,
        active: false,
      );

      await tester.pumpWidget(_wrap(AccountingPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );

      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('chart_of_accounts')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final parentTitle = find.text('9987 • Audit chart parent');
      final childTitle = find.text('9988 • Audit chart child');
      expect(parentTitle, findsOneWidget);
      expect(childTitle, findsOneWidget);
      expect(find.text('• ${tr.text('group')}'), findsOneWidget);
      expect(find.text('• ${tr.text('inactive')}'), findsOneWidget);

      final childTile = find.ancestor(
        of: childTitle,
        matching: find.byType(ListTile),
      );
      final indentedRow = find.ancestor(
        of: childTile,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Padding &&
              widget.padding ==
                  const EdgeInsetsDirectional.only(start: 22),
        ),
      );
      expect(indentedRow, findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '9988');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(parentTitle, findsNothing);
      expect(childTitle, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
