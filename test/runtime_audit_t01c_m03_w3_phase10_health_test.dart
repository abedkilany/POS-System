import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStore store;
  late bool storeReady;

  setUp(() async {
    storeReady = false;
    SharedPreferences.setMockInitialValues(const <String, Object>{});

    const secureStorageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>? ??
          const <Object?, Object?>{};
      final key = arguments['key']?.toString() ?? '';
      switch (call.method) {
        case 'read':
          return secureValues[key];
        case 'write':
          secureValues[key] = arguments['value']?.toString() ?? '';
          return null;
        case 'delete':
          secureValues.remove(key);
          return null;
        case 'containsKey':
          return secureValues.containsKey(key);
        case 'readAll':
          return Map<String, String>.from(secureValues);
        case 'deleteAll':
          secureValues.clear();
          return null;
        default:
          return null;
      }
    });

    await LocalDatabaseService.resetForTesting();
    await SqliteMigrationManager.initializeFreshSqlite();
    await LocalDatabaseService.useSqliteDatabaseForTesting(
      SqliteMigrationManager.database!,
    );
    await LocalDatabaseService.initialize();

    store = AppStore();
    await store.runtime.initialize();
    storeReady = true;
  });

  tearDown(() async {
    if (storeReady) {
      await store.runtime.prepareForShutdown();
      await LocalDatabaseService.flushPendingWrites();
      store.dispose();
    }
    await LocalDatabaseService.resetForTesting();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      null,
    );
  });

  testWidgets('maintenance page displays initialized SQLite health results',
      (tester) async {
    final db = SqliteMigrationManager.database!;
    final rawQuickCheck = await db.customSelect('PRAGMA quick_check;').get();
    final rawForeignKeyCheck =
        await db.customSelect('PRAGMA foreign_key_check;').get();
    expect(rawQuickCheck, isNotEmpty);
    expect(
      rawQuickCheck.expand((row) => row.data.values).map((value) => '$value'),
      everyElement('ok'),
    );
    expect(rawForeignKeyCheck, isEmpty);

    // MaintenancePage invokes `_refresh(deep: false)` after its first frame.
    // These are user-visible outcomes from that production route.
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
        home: MaintenancePage(store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Quick check'), findsOneWidget);
    expect(find.text('SQLite quick_check passed.'), findsOneWidget);
    expect(
      find.text('No SQLite foreign-key violations detected.'),
      findsOneWidget,
    );
  });
}
