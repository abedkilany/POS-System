import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapSalesPage(Widget child) => MaterialApp(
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

Future<AppStore> _storeWithHeldCart(WidgetTester tester, String suffix) async {
  final store = (await tester.runAsync(() async {
    final ready = await support.readyPhase5SqliteStore();
    await ready.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w1-held-delete-product-$suffix',
        code: 'M01-W1-DELETE-$suffix',
        name: 'M01 W1 held delete product',
        stock: 4,
        price: 12,
        cost: 5,
      ).copyWith(barcode: '2114440000${suffix == 'owner' ? '21' : '22'}'),
    );
    return ready;
  }))!;
  await tester.pumpWidget(_wrapSalesPage(SalesPage(store: store)));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
  final barcode = suffix == 'owner' ? '211444000021' : '211444000022';
  final scanner = find.byWidgetPredicate(
    (widget) =>
        widget is TextField &&
        widget.decoration?.labelText == tr.text('scan_barcode'),
  );
  expect(scanner, findsOneWidget);
  await tester.enterText(scanner, barcode);
  await tester.runAsync(
    () => tester.testTextInput.receiveAction(TextInputAction.done),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final hold = find.ancestor(
    of: find.text(tr.text('hold')),
    matching: find.byWidgetPredicate((widget) => widget is TextButton),
  );
  expect(hold, findsOneWidget);
  await tester.tap(hold);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final dialog = find.byType(AlertDialog);
  final name = find.descendant(of: dialog, matching: find.byType(TextField));
  expect(name, findsOneWidget);
  await tester.enterText(name, 'M01 W1 deletable cart $suffix');
  final confirm = find.descendant(
    of: dialog,
    matching: find.widgetWithText(FilledButton, tr.text('hold')),
  );
  await tester.runAsync(() => tester.tap(confirm));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  return store;
}

Future<String> _heldCartJson() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'sale_held_carts_v1'",
  ).getSingle();
  return row.read<String>('value');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'deleting a held cart persists an empty list across SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await _storeWithHeldCart(tester, 'owner');
      final originalDatabase = SqliteMigrationManager.database!;
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(
        (jsonDecode((await tester.runAsync(_heldCartJson))!) as List<dynamic>),
        hasLength(1),
      );

      final openHeldCarts = find.widgetWithText(
        TextButton,
        '${tr.text('restore')} (1)',
      );
      expect(openHeldCarts, findsOneWidget);
      await tester.tap(openHeldCarts);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final heldDialog = find.byType(AlertDialog);
      final delete = find.descendant(
        of: heldDialog,
        matching: find.byTooltip(tr.text('delete')),
      );
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_held_carts')), findsOneWidget);

      final persisted =
          jsonDecode((await tester.runAsync(_heldCartJson))!) as List<dynamic>;
      expect(persisted, isEmpty);
      expect(
        find.widgetWithText(TextButton, '${tr.text('restore')} (1)'),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: heldDialog,
          matching: find.widgetWithText(TextButton, tr.text('close')),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedStore = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        expect(identical(reopenedDatabase, originalDatabase), isFalse);
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final reopened = AppStore();
        addTearDown(() async {
          await reopened.runtime.prepareForShutdown();
          reopened.dispose();
        });
        await reopened.runtime.initialize();
        expect(await reopened.security.login('owner', 'OwnerPass123'), isTrue);
        await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
        return reopened;
      });
      await tester.pumpWidget(
        _wrapSalesPage(SalesPage(store: reopenedStore!)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(jsonDecode((await tester.runAsync(_heldCartJson))!), isEmpty);
      expect(
        find.widgetWithText(TextButton, '${tr.text('restore')} (1)'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'view-only actor cannot open the held-cart delete controls',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await _storeWithHeldCart(tester, 'viewer');
      const grants = <String>{AppPermission.salesView};
      await tester.runAsync(() => store.security.applySessionUser(
            activeUser: const AppUser(
              id: 'm01-w1-held-delete-viewer',
              fullName: 'M01 W1 held delete viewer',
              username: 'm01-w1-held-delete-viewer',
              roleId: 'm01-w1-held-delete-viewer-role',
              passwordHash: '',
              extraPermissions: grants,
            ),
            currentRole: 'M01 W1 held delete viewer',
            permissions: grants,
            rememberLogin: false,
          ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(store.security.canViewSales, isTrue);
      expect(store.security.canSell, isFalse);
      final restore = find.widgetWithText(
        TextButton,
        '${tr.text('restore')} (1)',
      );
      expect(restore, findsOneWidget);
      expect(tester.widget<TextButton>(restore).onPressed, isNull);
      expect(
        (jsonDecode((await tester.runAsync(_heldCartJson))!) as List<dynamic>),
        hasLength(1),
      );
      expect(find.byTooltip(tr.text('delete')), findsNothing);
    },
  );

  testWidgets(
    'deleting a stale held-cart identity keeps the empty list unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _storeWithHeldCart(tester, 'stale');
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final openHeldCarts = find.widgetWithText(
        TextButton,
        '${tr.text('restore')} (1)',
      );
      await tester.tap(openHeldCarts);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final delete = find.byTooltip(tr.text('delete'));
      expect(delete, findsOneWidget);
      final onPressed = tester.widget<IconButton>(delete).onPressed;
      expect(onPressed, isNotNull);

      // Keep the callback's captured cart identity and invoke it after the
      // first call has removed that identity from the in-memory list.
      onPressed!();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_held_carts')), findsOneWidget);
      onPressed();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(
        jsonDecode((await tester.runAsync(_heldCartJson))!) as List<dynamic>,
        isEmpty,
      );
      expect(find.text(tr.text('no_held_carts')), findsOneWidget);
    },
  );
}
