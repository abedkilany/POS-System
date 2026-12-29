import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/tax_profile.dart';
import 'package:ventio/models/user_role.dart';

const _storeId = 'R17-A01-W1-ACC016';
const _branchId = 'R17-A01-W1-ACC016-BR';

Future<AppStore> _readyStore(VentioDriftDatabase database) async {
  SharedPreferences.setMockInitialValues(const <String, Object>{});
  const channel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final secureValues = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    final arguments = call.arguments as Map<Object?, Object?>? ??
        const <Object?, Object?>{};
    switch (call.method) {
      case 'read':
        return secureValues[arguments['key'] as String];
      case 'write':
        secureValues[arguments['key'] as String] =
            arguments['value'] as String? ?? '';
        return null;
      case 'delete':
        secureValues.remove(arguments['key'] as String);
        return null;
      case 'containsKey':
        return secureValues.containsKey(arguments['key'] as String);
      case 'readAll':
        return secureValues;
      case 'deleteAll':
        secureValues.clear();
        return null;
    }
    return null;
  });

  await BusinessSqliteStore.markFreshInstallValidated(database);
  await SyncSqliteStore.markSyncMigrationCompleted(database);
  await LocalDatabaseService.useSqliteDatabaseForTesting(database);
  await LocalDatabaseService.initialize();

  final store = AppStore();
  await store.runtime.initialize();
  await store.security.recoverOnlineStoreOwnerIdentity(
    storeId: _storeId,
    branchId: _branchId,
    storeName: 'R17 ACC-016 replay fixture',
    username: 'owner',
    password: 'OwnerPass123',
    deviceRole: DeviceRole.host,
    syncMode: SyncMode.localOnly,
  );
  expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!,
    currentRole: 'Admin',
    permissions: Set<String>.from(AppPermission.all),
    rememberLogin: true,
  );
  await store.runtime.ensureHeavyDataLoaded(failOnError: true);
  return store;
}

Future<int> _profileEventCount(VentioDriftDatabase database) async {
  final row = await database.customSelect(
    "SELECT COUNT(*) AS count FROM sync_events "
    "WHERE entity_type = 'store_profile' AND entity_id = 'store' ",
  ).getSingle();
  return row.read<int>('count');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replaying the selected default tax profile preserves state without a second sync event',
    () async {
      await LocalDatabaseService.resetForTesting();
      await SqliteMigrationManager.resetForTesting();
      final database = VentioDriftDatabase(NativeDatabase.memory());
      await database.initializeFoundation();
      final store = await _readyStore(database);
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.resetForTesting();
        await SqliteMigrationManager.resetForTesting();
        await database.close();
      });

      final selectedProfiles = <TaxProfile>[
        TaxProfile.standardZero.copyWith(
          code: 'VAT',
          name: 'Standard VAT',
          ratePercent: 17.5,
        ),
        TaxProfile.zeroRated,
        TaxProfile.exempt,
      ];
      await store.accounting.updateTaxConfiguration(
        profiles: selectedProfiles,
        defaultTaxProfileId: TaxProfile.standardId,
      );
      final firstEventCount = await _profileEventCount(database);
      final firstProfile = store.runtime.profile;

      await store.accounting.updateTaxConfiguration(
        profiles: selectedProfiles,
        defaultTaxProfileId: TaxProfile.standardId,
      );

      expect(store.runtime.profile.toJson(), firstProfile.toJson());
      expect(await _profileEventCount(database), firstEventCount);
    },
  );
}
