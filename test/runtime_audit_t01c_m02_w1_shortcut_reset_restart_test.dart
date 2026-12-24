import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _settings(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(
        body: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.system,
          store: store,
        ),
      ),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets('M02-W1 shortcut reset survives SQLite and AppStore reopen', (tester) async {
    final previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = previousPlatform);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = (await tester.runAsync(support.readyPhase5SqliteStore))!;
    const permissions = {AppPermission.settingsView};
    await tester.runAsync(() => store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-shortcut-viewer',
        fullName: 'Shortcut settings viewer',
        username: 'm02-w1-shortcut-viewer',
        passwordHash: '',
        roleId: 'm02-w1-shortcut-viewer',
        extraPermissions: permissions,
      ),
      currentRole: 'Shortcut settings viewer',
      permissions: permissions,
      rememberLogin: false,
    ));
    await tester.runAsync(() async {
      final defaults = SaleShortcutSettings.defaults();
      await SaleShortcutSettings(
        saleBindings: {
          ...defaults.saleBindings,
          SaleShortcutAction.searchProduct: 'F6',
        },
        paymentBindings: defaults.paymentBindings,
        purchasesBindings: defaults.purchasesBindings,
        purchaseDialogBindings: defaults.purchaseDialogBindings,
      ).save();
    });
    expect(SaleShortcutSettings.load().saleBindings[SaleShortcutAction.searchProduct], 'F6');

    await tester.pumpWidget(_settings(store));
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shortcuts'));
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore defaults'));
    await tester.pump();
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (SaleShortcutSettings.load()
              .saleBindings[SaleShortcutAction.searchProduct] !=
          SaleShortcutSettings.defaultSaleBindings[SaleShortcutAction.searchProduct]) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('Shortcut defaults did not persist before timeout.');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    expect(SaleShortcutSettings.load().saleBindings[SaleShortcutAction.searchProduct], 'F2');

    await tester.runAsync(support.shutdownPhase5SqliteStoreForTesting);
    final status = await tester.runAsync(
      SqliteMigrationManager.initializeFromExistingSqliteIfValidated,
    );
    expect(status?.sqliteFoundationReady, isTrue);
    await tester.runAsync(() async {
      await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
      await LocalDatabaseService.initialize();
    });
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await tester.runAsync(() async {
      await restarted.runtime.initialize(hydrateHeavyData: false);
    });
    expect(
      SaleShortcutSettings.load().saleBindings[SaleShortcutAction.searchProduct],
      'F2',
    );
  });
}
