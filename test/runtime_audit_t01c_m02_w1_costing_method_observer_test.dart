import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settingsHarness(AppStore store, {Key? key}) => MaterialApp(
      key: key,
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

Finder _costingCard() => find.ancestor(
      of: find.text('Inventory costing method'),
      matching: find.byType(Card),
    );

Future<void> _openCurrencyPricing(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(_settingsHarness(store));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Currency & Pricing'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  testWidgets(
    'AUD-T01C-M02-W1-INV-034 empty costing history renders the fixed method',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      expect(store.catalog.costingMethodHistory, isEmpty);
      expect(
        store.inventory.inventoryCostingMethod,
        InventoryCostingMethod.batch,
      );

      await _openCurrencyPricing(tester, store);

      expect(find.text('Inventory costing method'), findsOneWidget);
      expect(find.text('Current method: Unified Batch'), findsOneWidget);
      expect(find.text('Unified Batch'), findsOneWidget);
      expect(find.text('History'), findsNothing);
      expect(
        find.descendant(
          of: _costingCard(),
          matching: find.byIcon(Icons.lock_outline),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _costingCard(),
          matching: find.byType(IconButton),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'AUD-T01C-M02-W1-INV-034 settings reads persisted costing policy and history',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.batch,
        reason: 'M02 W1 costing observer fixture',
      );
      final database = SqliteMigrationManager.database!;
      final persisted = await BusinessSqliteStore.readCostingMethodHistory(
        database,
      );
      expect(persisted, hasLength(1));
      expect(persisted.single.method, InventoryCostingMethod.batch);
      expect(persisted.single.reason, 'M02 W1 costing observer fixture');
      final raw = await database.customSelect(
        '''
        SELECT method, reason FROM costing_method_history
        WHERE id = ?
        ''',
        variables: [Variable<String>(persisted.single.id)],
      ).getSingle();
      expect(raw.read<String>('method'), InventoryCostingMethod.batch.code);
      expect(raw.read<String>('reason'), 'M02 W1 costing observer fixture');

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-settings-viewer',
          fullName: 'Settings viewer',
          username: 'm02-w1-settings-viewer',
          passwordHash: '',
          roleId: 'm02-w1-settings-viewer',
          extraPermissions: <String>{AppPermission.settingsView},
        ),
        currentRole: 'Settings viewer',
        permissions: const <String>{AppPermission.settingsView},
        rememberLogin: false,
      );
      await _openCurrencyPricing(tester, store);
      expect(find.text('Current method: Unified Batch'), findsOneWidget);
      expect(find.text('M02 W1 costing observer fixture'), findsOneWidget);
      expect(
        find.descendant(
          of: _costingCard(),
          matching: find.byIcon(Icons.lock_outline),
        ),
        findsOneWidget,
      );

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-settings-denied',
          fullName: 'No settings access',
          username: 'm02-w1-settings-denied',
          passwordHash: '',
          roleId: 'm02-w1-settings-denied',
        ),
        currentRole: 'No settings access',
        permissions: const <String>{},
        rememberLogin: false,
      );
      await tester.pumpWidget(
        _settingsHarness(store, key: const ValueKey<String>('no-settings')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Currency & Pricing'), findsNothing);
      expect(find.text('Inventory costing method'), findsNothing);
      expect(find.text('M02 W1 costing observer fixture'), findsNothing);
    },
  );
}
