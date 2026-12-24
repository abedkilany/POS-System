import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/src/callback.dart';
import 'package:printing/src/interface.dart';
import 'package:printing/src/output_type.dart';
import 'package:printing/src/printer.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/suppliers/suppliers_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

class _StatementPrintObserver extends PrintingPlatform {
  bool called = false;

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
    called = true;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only statement print dispatch is observed.');
}

Future<void> _setSupplierStatementActor(AppStore store,
    {required bool canViewLedger}) async {
  final grants = <String>{AppPermission.suppliersView};
  if (canViewLedger) grants.add(AppPermission.suppliersLedgerView);
  final actorId = canViewLedger
      ? 'm01-w1-supplier-statement-viewer'
      : 'm01-w1-supplier-statement-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-supplier-statement-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Widget _wrapSupplierPage(Widget child) => MaterialApp(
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
    'supplier ledger grant enables statement print and view-only actor cannot use it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-statement-supplier',
            name: 'M01 W1 statement supplier',
            phone: '555-0110',
            address: 'Audit address',
            notes: '',
          ),
        );
        await _setSupplierStatementActor(ready, canViewLedger: true);
        return ready;
      }))!;

      await tester.pumpWidget(
        _wrapSupplierPage(SuppliersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final statement = find.byTooltip(tr.text('print_account_statement'));
      expect(statement, findsOneWidget);
      expect(tester.widget<IconButton>(statement).onPressed, isNotNull);

      await tester.runAsync(
          () => _setSupplierStatementActor(store, canViewLedger: false));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final restricted = find.byTooltip(tr.text('print_account_statement'));
      expect(restricted, findsOneWidget);
      expect(tester.widget<IconButton>(restricted).onPressed, isNull);
    },
  );

  testWidgets(
    'cancelling the supplier statement date range produces no print output',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateSupplier(
          const Supplier(
            id: 'm01-w1-statement-cancel-supplier',
            name: 'M01 W1 statement cancel supplier',
            phone: '555-0111',
            address: 'Audit address',
            notes: '',
          ),
        );
        await _setSupplierStatementActor(ready, canViewLedger: true);
        return ready;
      }))!;
      final observer = _StatementPrintObserver();
      final previousPlatform = PrintingPlatform.instance;
      PrintingPlatform.instance = observer;
      addTearDown(() => PrintingPlatform.instance = previousPlatform);

      await tester.pumpWidget(
        _wrapSupplierPage(SuppliersPage(store: store)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SuppliersPage)));
      final statement = find.byTooltip(tr.text('print_account_statement'));
      expect(statement, findsOneWidget);
      await tester.tap(statement);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(DateRangePickerDialog), findsNothing);
      expect(observer.called, isFalse);
    },
  );
}
