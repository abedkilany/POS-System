import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';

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
    'accounting controls stay unavailable to a user without accounting permission',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final account = await AccountingService.createAccount(
        code: '9989',
        name: 'Permission-gated audit account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.now(),
        description: 'Permission-gated audit journal',
        lines: <JournalLineDraft>[
          JournalLineDraft(accountId: account.id, debit: 41, credit: 0),
          const JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 41),
        ],
      );
      await AccountingService.createAccountingPeriod(
        name: 'Permission-gated open period',
        startDate: DateTime.utc(2037, 1, 1),
        endDate: DateTime.utc(2037, 12, 31),
        createdBy: 'audit-fixture',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'w03-read-only-accounting',
          fullName: 'Read-only accounting user',
          username: 'w03-read-only-accounting',
          passwordHash: '',
          roleId: 'w03-no-accounting-permission',
        ),
        currentRole: 'Read only',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await tester.pumpWidget(_wrap(AccountingPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );

      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('chart_of_accounts')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final createAccount = find.ancestor(
        of: find.text(tr.text('new_account')),
        matching: find.byType(FilledButton),
      );
      expect(createAccount, findsOneWidget);
      expect(tester.widget<FilledButton>(createAccount).onPressed, isNull);
      final accountRow = find.ancestor(
        of: find.text('9989 • Permission-gated audit account'),
        matching: find.byType(ListTile),
      );
      expect(accountRow, findsOneWidget);
      expect(tester.widget<ListTile>(accountRow).trailing, isNull);

      await tester.tap(find.text('Journal entries').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip('Edit manual journal'), findsNothing);

      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('accounting_periods')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final openPeriod = find.widgetWithText(
        ListTile,
        'Permission-gated open period',
      );
      expect(openPeriod, findsOneWidget);
      expect(
        find.descendant(of: openPeriod, matching: find.text(tr.text('close'))),
        findsNothing,
      );
      for (final key in const <String>[
        'manual_journal',
        'create_period',
        'cost_center',
        'branch',
      ]) {
        final button = find.ancestor(
          of: find.text(tr.text(key)),
          matching: find.byType(FilledButton),
        );
        expect(button, findsOneWidget, reason: 'Control $key should be shown.');
        expect(
          tester.widget<FilledButton>(button).onPressed,
          isNull,
          reason: 'Control $key must be disabled without accounting permission.',
        );
      }
      expect(find.text(tr.text('close')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'repeated manual-journal click opens only one post request dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(_wrap(AccountingPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final button = find.ancestor(
        of: find.text(tr.text('manual_journal')),
        matching: find.byType(FilledButton),
      );
      final onPressed = tester.widget<FilledButton>(button).onPressed;
      expect(onPressed, isNotNull);
      onPressed!();
      onPressed();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'W03 confirmed replay journal');
      await tester.enterText(find.byType(TextField).at(1), '24');
      await tester.enterText(find.byType(TextField).at(2), '24');
      await tester.tap(find.text(tr.text('post')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final entries = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE description = 'W03 confirmed replay journal' AND status = 'posted' AND deleted_at = ''",
      ).getSingle();
      expect(entries.read<int>('n'), 1);
      final lines = await SqliteMigrationManager.database!.customSelect(
        "SELECT SUM(debit) AS debit, SUM(credit) AS credit FROM journal_lines jl JOIN journal_entries je ON je.id = jl.entry_id WHERE je.description = 'W03 confirmed replay journal' AND je.status = 'posted' AND je.deleted_at = ''",
      ).getSingle();
      expect((lines.data['debit'] as num).toDouble(), 24);
      expect((lines.data['credit'] as num).toDouble(), 24);
    },
  );

  testWidgets(
    'repeated period-create click opens only one create request dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(_wrap(AccountingPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final button = find.ancestor(
        of: find.text(tr.text('create_period')),
        matching: find.byType(FilledButton),
      );
      final onPressed = tester.widget<FilledButton>(button).onPressed;
      expect(onPressed, isNotNull);
      onPressed!();
      onPressed();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'W03 confirmed replay period');
      await tester.tap(find.text(tr.text('create')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final periods = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM accounting_periods WHERE name = ?',
        variables: <Variable<Object>>[Variable<String>('W03 confirmed replay period')],
      ).getSingle();
      expect(periods.read<int>('n'), 1);
    },
  );
}
