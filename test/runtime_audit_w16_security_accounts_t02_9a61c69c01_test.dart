// T02 targeted integration: b74597967bc259f5820cfb8e60e1daf2594ba5a4
// Original witness: test/runtime_audit_w16_security_accounts_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/main.dart' as ventio_entry;
import 'package:ventio/features/account/store_account_dashboard_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<bool> _authorize(AppStore store, String action) =>
    store.security.authorizeSensitiveAction(
      action: action,
      password: 'OwnerPass123',
    );

Future<void> _reopenValidatedSqlite() async {
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

void main() {
  group('W16 account behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(support.shutdownPhase5SqliteStoreForTesting);


    test('AUD-T01C-W16-SEC-001 first bootstrap persists after SQLite reopen', () async {
      // AUD-T01C-W16-SEC-001-RESTART: successful initial setup survives a fresh store.
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);

      await StoreBootstrapService.completeInitialAdminSetup(
        store,
        fullName: 'First Bootstrap Owner',
        username: 'first_bootstrap_owner',
        password: 'FirstBootstrapPass123',
        requestId: 'w16-bootstrap-restart-001',
      );
      final created = store.security.users.single;
      final identityAfterSetup = store.runtime.identity;
      expect(created.username, 'first_bootstrap_owner');
      expect(identityAfterSetup.deviceRole, DeviceRole.host);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .singleWhere((item) => item.id == created.id)
            .passwordHash,
        isNot('FirstBootstrapPass123'),
      );

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(
          restarted.runtime.identity.toJson(),
          identityAfterSetup.toJson(),
        );
        final persisted = restarted.security.users.single;
        expect(persisted.id, created.id);
        expect(persisted.username, 'first_bootstrap_owner');
        expect(persisted.fullName, 'First Bootstrap Owner');
        expect(await restarted.security.login('FIRST_BOOTSTRAP_OWNER', 'FirstBootstrapPass123'), isTrue);
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }
    });































  });
}
