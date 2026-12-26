import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _branchCode = 'AUD-ACC022-BRANCH';
const _branchName = 'ACC022 Permission Branch';

Future<List<Map<String, Object?>>> _branchSnapshot() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT id, code, name, is_active FROM accounting_branches "
    "WHERE code = ? AND deleted_at = '' ORDER BY id",
    variables: const <Variable<Object>>[Variable<String>(_branchCode)],
  ).get();
  return rows
      .map((row) => <String, Object?>{
            'id': row.read<String>('id'),
            'code': row.read<String>('code'),
            'name': row.read<String>('name'),
            'is_active': row.read<int>('is_active'),
          })
      .toList(growable: false);
}

Future<void> _setActor(
  AppStore store, {
  required String id,
  required Set<String> permissions,
}) async {
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      passwordHash: '',
      roleId: '$id-role',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

Future<void> _mountAccountingAdmin(WidgetTester tester, AppStore store) async {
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
  await tester.tap(find.text('Financial reports').last);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.tap(find.text('Accounting administration').last);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-ACC022-PERMISSIONS.
  testWidgets(
    'accounting branch creation is disabled for viewer and persists for manager',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final before = await _branchSnapshot();
      expect(before, isEmpty);

      await _setActor(
        store,
        id: 'm01-w3-acc022-accounting-reader',
        permissions: const <String>{AppPermission.accountingView},
      );
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);
      await _mountAccountingAdmin(tester, store);
      final tr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final branchButton = find.ancestor(
        of: find.text(tr.text('branch')),
        matching: find.byType(FilledButton),
      );
      expect(branchButton, findsOneWidget);
      expect(tester.widget<FilledButton>(branchButton).onPressed, isNull);
      expect(await _branchSnapshot(), before);

      await _setActor(
        store,
        id: 'm01-w3-acc022-accounting-manager',
        permissions: const <String>{
          AppPermission.accountingView,
          AppPermission.accountingManage,
        },
      );
      expect(store.security.canManageAccounting, isTrue);
      await _mountAccountingAdmin(tester, store);
      final managerTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final enabledBranchButton = find.ancestor(
        of: find.text(managerTr.text('branch')),
        matching: find.byType(FilledButton),
      );
      expect(enabledBranchButton, findsOneWidget);
      expect(tester.widget<FilledButton>(enabledBranchButton).onPressed,
          isNotNull);
      await tester.tap(enabledBranchButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, _branchCode);
      await tester.enterText(find.byType(TextField).last, _branchName);
      await tester.tap(find.text(managerTr.text('create')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final after = await _branchSnapshot();
      expect(after, hasLength(1));
      expect(after.single['code'], _branchCode);
      expect(after.single['name'], _branchName);
      expect(after.single['is_active'], 1);
    },
  );
}
