import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _CapturedPrint {
  String? name;
  PdfPageFormat? format;
  final bytes = Completer<Uint8List>();
}

class _PrintOutputObserver extends PrintingPlatform {
  _PrintOutputObserver(this.capture);

  final _CapturedPrint capture;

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
    capture.name = name;
    capture.format = format;
    capture.bytes.complete(await onLayout(format));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only PDF layout is observed by this fixture.');
}

Widget _wrapCashPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

Future<void> _setCashReportActor(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.cashBoxView} : <String>{};
  final actorId =
      allowed ? 'm01-w1-cash-report-viewer' : 'm01-w1-cash-report-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-cash-report-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'closed shift report loads ledger movement and prints the selected persisted shift',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      await db.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 87, ?, ?, 'store-1', 'main')
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-shift-report-location'),
        const Variable<String>('M01-W1-SHIFT-REPORT'),
        const Variable<String>('M01 W1 report drawer'),
        const Variable<String>('2042-03-06T10:00:00.000Z'),
        const Variable<String>('2042-03-06T11:00:00.000Z'),
      ]);
      await db.customInsert('''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, closed_at, status,
           opening_balance, expected_cash, counted_cash, difference, opened_by,
           closed_by, store_id, branch_id, updated_at)
        VALUES (?, ?, ?, ?, ?, 'closed', 75, 87, 87, 0, 'M01 W1 cashier',
                'M01 W1 manager', 'store-1', 'main', ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-shift-report-session'),
        const Variable<String>('M01-W1-SHIFT'),
        const Variable<String>('m01-w1-shift-report-location'),
        const Variable<String>('2042-03-06T10:00:00.000Z'),
        const Variable<String>('2042-03-06T11:00:00.000Z'),
        const Variable<String>('2042-03-06T11:00:00.000Z'),
      ]);

      await db.customInsert('''
        INSERT INTO cash_ledger_transactions
          (id, type, direction, amount, cash_location_id,
           cash_drawer_session_id, occurred_at, created_at, updated_at)
        VALUES (?, 'receipt', 'in', 12, ?, ?, ?, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-shift-report-ledger-row'),
        const Variable<String>('m01-w1-shift-report-location'),
        const Variable<String>('m01-w1-shift-report-session'),
        const Variable<String>('2042-03-06T10:30:00.000Z'),
        const Variable<String>('2042-03-06T10:30:00.000Z'),
        const Variable<String>('2042-03-06T10:30:00.000Z'),
      ]);
      final persistedMovement = await db.customSelect(
        'SELECT direction, amount, cash_location_id, cash_drawer_session_id '
        'FROM cash_ledger_transactions WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-report-ledger-row'),
        ],
      ).getSingle();
      expect(persistedMovement.read<String>('direction'), 'in');
      expect(persistedMovement.read<double>('amount'), 12);
      expect(persistedMovement.read<String>('cash_location_id'),
          'm01-w1-shift-report-location');
      expect(persistedMovement.read<String>('cash_drawer_session_id'),
          'm01-w1-shift-report-session');

      final persistedSession = await db.customSelect(
        'SELECT status, cash_location_id, opening_balance, expected_cash, '
        'counted_cash, difference FROM cash_drawer_sessions WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-report-session'),
        ],
      ).getSingle();
      expect(persistedSession.read<String>('status'), 'closed');
      expect(persistedSession.read<String>('cash_location_id'),
          'm01-w1-shift-report-location');
      expect(persistedSession.read<double>('opening_balance'), 75);
      expect(persistedSession.read<double>('expected_cash'), 87);
      expect(persistedSession.read<double>('counted_cash'), 87);
      expect(persistedSession.read<double>('difference'), 0);

      final observer = _CapturedPrint();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = _PrintOutputObserver(observer);
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(_wrapCashPage(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reportAction = find.widgetWithText(OutlinedButton, 'Reports');
      expect(reportAction, findsOneWidget);
      await tester.tap(reportAction);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01-W1-SHIFT • M01 W1 report drawer'), findsOneWidget);
      final detailSwitch = find.byType(SwitchListTile);
      expect(detailSwitch, findsOneWidget);
      await tester.tap(detailSwitch);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Detailed report'), findsOneWidget);
      final print = find.widgetWithText(FilledButton, 'Print');
      expect(print, findsOneWidget);
      final bytes = await tester.runAsync(() async {
        await tester.tap(print);
        return observer.bytes.future.timeout(const Duration(seconds: 10));
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(observer.name, 'shift-M01-W1-SHIFT');
      expect(observer.format?.width, PdfPageFormat.a4.width);
      expect(observer.format?.height, PdfPageFormat.a4.height);
      expect(bytes, isNotNull);
      expect(String.fromCharCodes(bytes!), startsWith('%PDF-'));
    },
  );

  testWidgets(
    'closed shift report shows the empty state without a print action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();

      await tester.pumpWidget(_wrapCashPage(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reportAction = find.widgetWithText(OutlinedButton, 'Reports');
      expect(reportAction, findsOneWidget);
      await tester.tap(reportAction);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('No closed shifts found.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Print'), findsNothing);
    },
  );

  testWidgets(
    'cash view grant opens shift reports and a restricted actor cannot reach them',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setCashReportActor(ready, allowed: true);
        return ready;
      });
      expect(store, isNotNull);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: MainShell(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: store!,
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canViewCashBox, isTrue);
      expect(find.byType(CashPage), findsOneWidget);
      final reportAction = find.widgetWithText(OutlinedButton, 'Reports');
      expect(reportAction, findsOneWidget);
      await tester.tap(reportAction);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('No closed shifts found.'), findsOneWidget);

      await tester.runAsync(() => _setCashReportActor(store, allowed: false));
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: MainShell(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: store,
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canViewCashBox, isFalse);
      expect(find.byType(CashPage), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Reports'), findsNothing);
    },
  );

}
