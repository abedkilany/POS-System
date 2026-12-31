import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/security/login_gate_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-SEC-013-I-01 reserved store name blocks online registration before local provisioning',
    (tester) async {
      await support.readyPhase5SqliteStore();
      await support.shutdownPhase5SqliteStoreForTesting();
      final status = await SqliteMigrationManager
          .initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      await SqliteMigrationManager.database!.customStatement(
        'DELETE FROM app_users',
      );

      final store = AppStore();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
      });
      await store.runtime.initialize(hydrateHeavyData: false);
      await store.runtime.ensureHeavyDataLoaded(failOnError: true);
      expect(store.security.hasLocalAdminUser, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: LoginGatePage(
            store: store,
            child: const SizedBox.shrink(),
            onLocaleChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(LoginGatePage)),
      );
      await tester.tap(find.text(tr.text('register')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, tr.text('store_name')),
        'ventio',
      );
      await tester.enterText(
        find.widgetWithText(TextField, tr.text('new_username')),
        'valid_owner',
      );
      await tester.enterText(
        find.widgetWithText(TextField, tr.text('new_password')),
        'ValidOwnerPass123',
      );
      await tester.enterText(
        find.widgetWithText(TextField, tr.text('confirm_password')),
        'ValidOwnerPass123',
      );
      await tester.tap(find.text(tr.text('register_admin')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'ventio is reserved for platform accounts. Choose another store name.',
        ),
        findsOneWidget,
      );
      expect(store.security.hasLocalAdminUser, isFalse);
      expect(store.security.users, isEmpty);
    },
  );
}
