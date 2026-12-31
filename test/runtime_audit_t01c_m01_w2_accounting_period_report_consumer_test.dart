import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-ACC020-CROSS created accounting period is consumed by owner close action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );

      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('create_period')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      const periodName = 'M01 W2 owner-created close period';
      await tester.enterText(find.byType(TextField).last, periodName);
      await tester.tap(find.text(tr.text('create')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final created = await db.customSelect(
        'SELECT id, status, start_date, end_date FROM accounting_periods WHERE name = ?',
        variables: const <Variable<Object>>[Variable<String>(periodName)],
      ).getSingle();
      final periodId = created.read<String>('id');
      expect(created.read<String>('status'), 'open');
      expect(created.read<String>('start_date'), isNotEmpty);
      expect(created.read<String>('end_date'), isNotEmpty);

      await tester.tap(find.text(tr.text('accounting_periods')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final periodRow = find.ancestor(
        of: find.text(periodName),
        matching: find.byType(ListTile),
      );
      expect(periodRow, findsOneWidget);
      await tester.tap(
        find.descendant(of: periodRow, matching: find.text(tr.text('close'))),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('close_period')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final closed = await db.customSelect(
        'SELECT status, closed_at FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      expect(closed.read<String>('status'), 'closed');
      expect(closed.read<String>('closed_at'), isNotEmpty);
      final auditRows = await db.customSelect(
        '''
        SELECT action, entity_type, entity_id
        FROM accounting_audit_log
        WHERE action = 'close_period' AND entity_type = 'accounting_period'
          AND entity_id = ?
        ''',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).get();
      expect(auditRows, hasLength(1));
      expect(auditRows.single.read<String>('entity_id'), periodId);
    },
  );
}
