import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _categoriesKey = 'expense_categories_master_v1';

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: ExpensesPage(store: store)),
    );

Future<String> _storedCatalog() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: const <Variable<Object>>[Variable<String>(_categoriesKey)],
  ).getSingle();
  return row.read<String>('value');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP012-RETRY-IDEMPOTENCY
  testWidgets(
    'replaying an expense category create with the same natural key does not add a second active row',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        const permissions = <String>{AppPermission.expensesManage};
        await ready.security.applySessionUser(
          activeUser: const AppUser(
            id: 'm01-w3-exp012-retry-manager',
            fullName: 'Expense category manager',
            username: 'm01-w3-exp012-retry-manager',
            roleId: 'm01-w3-exp012-retry-manager',
            passwordHash: '',
            extraPermissions: permissions,
          ),
          currentRole: 'Expense category manager',
          permissions: permissions,
          rememberLogin: false,
        );
        return ready;
      }))!;
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

      Future<void> openCategoryManager() async {
        await tester.tap(find.text(tr.text('add_expense')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      Future<void> submitCategory(String english, String arabic) async {
        await tester.tap(find.text(tr.text('add')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.first, english);
        await tester.enterText(fields.last, arabic);
        await tester.tap(find.text(tr.text('save')));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      await openCategoryManager();
      await submitCategory('M01 W3 Replay Category', 'فئة إعادة المحاولة');
      expect(find.text('M01 W3 Replay Category'), findsOneWidget);
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterFirstCreate = await tester.runAsync(_storedCatalog);
      final firstCategories = (jsonDecode(afterFirstCreate!) as List<dynamic>)
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList(growable: false);
      expect(
        firstCategories.where((entry) =>
            entry['en'] == 'M01 W3 Replay Category' &&
            entry['archived'] != true),
        hasLength(1),
      );
      await tester.tap(find.text(tr.text('cancel')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await openCategoryManager();
      await submitCategory('m01 w3 replay category', 'محاولة مكررة');
      expect(find.text('M01 W3 Replay Category'), findsOneWidget);
      await tester.tap(find.text(tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final afterReplay = await tester.runAsync(_storedCatalog);
      expect(afterReplay, afterFirstCreate);
      final replayedCategories = (jsonDecode(afterReplay!) as List<dynamic>)
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .toList(growable: false);
      expect(
        replayedCategories.where((entry) =>
            entry['en'].toString().toLowerCase() ==
                'm01 w3 replay category' &&
            entry['archived'] != true),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
