import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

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

Future<void> _applyExpenseViewer(AppStore store, {required bool denied}) async {
  final blocked = <String>{
    AppPermission.expensesManage,
    if (denied) AppPermission.expensesView,
  };
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!.copyWith(deniedPermissions: blocked),
    currentRole: 'Expense viewer',
    permissions: Set<String>.from(AppPermission.all),
    rememberLogin: true,
  );
}

Future<List<Map<String, Object?>>> _persistedExpense(String id) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT id, title, category, amount, status, deleted_at '
    'FROM expenses WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).get();
  return rows.map((row) => Map<String, Object?>.from(row.data)).toList();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-EXP011-PERMISSIONS denied expense viewer cannot dispatch individual print',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      final at = DateTime.utc(2026, 9, 10, 12);
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: 't01c-exp011-denied-print',
          title: 'T01C restricted print expense',
          category: 'Office',
          amount: 24,
          date: at,
          notes: 'permission fixture',
          status: 'Draft',
          createdAt: at,
          updatedAt: at,
          deviceId: store.runtime.identity.deviceId,
          storeId: store.runtime.identity.storeId,
          branchId: store.runtime.identity.branchId,
        ),
      );
      final before = await _persistedExpense('t01c-exp011-denied-print');
      var printCalls = 0;
      const channel = MethodChannel('net.nfet.printing');
      final messenger = TestDefaultBinaryMessengerBinding.instance
          .defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'printPdf') printCalls++;
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await _applyExpenseViewer(store, denied: true);
      await tester.pumpWidget(_wrap(ExpensesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.byTooltip('Print Expense'), findsNothing);
      expect(await _persistedExpense('t01c-exp011-denied-print'), before);
      expect(printCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
