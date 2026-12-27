import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/google_drive_backup_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/store_profile.dart';

import 'helpers/settings_page_source.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  group('Settings behavior contracts', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
    });

    test(
      'organization and financial profile edits persist across SQLite reload',
      () async {
        const originalBranch = OrganizationBranch(
          id: 'branch-main',
          name: 'Main',
          code: 'MAIN',
          address: 'Old address',
          phone: '111',
        );
        const editedBranch = OrganizationBranch(
          id: 'branch-main',
          name: 'Main Updated',
          code: 'MAIN',
          address: 'New address',
          phone: '222',
        );
        const addedBranch = OrganizationBranch(
          id: 'branch-north',
          name: 'North',
          code: 'NORTH',
          address: 'North Street',
          phone: '333',
        );

        await store.runtime.updateStoreProfile(
          store.runtime.profile.copyWith(branches: const [originalBranch]),
        );

        final profile = store.runtime.profile.copyWith(
          name: 'Updated Store',
          tradeName: 'Updated Trade Name',
          legalName: 'Updated Legal Name',
          phone: '555-0101',
          email: 'office@example.test',
          website: 'https://example.test',
          vatNumber: 'VAT-100',
          taxRegistrationNumber: 'TAX-200',
          commercialRegisterNumber: 'CR-300',
          country: 'Lebanon',
          governorate: 'Akkar',
          city: 'Halba',
          address: 'Main Street',
          logoDataBase64: 'cG5nLWRhdGE=',
          logoFileName: 'updated-logo.png',
          logoMimeType: 'image/png',
          branches: const [editedBranch, addedBranch],
          currency: 'LBP',
          baseCurrency: 'LBP',
          currencies: const [
            FinancialCurrency(
              code: 'USD',
              name: 'US Dollar',
              symbol: r'$',
              decimalPlaces: 2,
              cashDecimalPlaces: 2,
            ),
            FinancialCurrency(
              code: 'LBP',
              name: 'Lebanese Pound',
              symbol: 'LBP',
              decimalPlaces: 0,
              cashDecimalPlaces: 0,
            ),
          ],
          exchangeRates: [
            CurrencyExchangeRate(
              id: 'settings-fx-1',
              fromCurrency: 'USD',
              toCurrency: 'LBP',
              rate: 90000,
              effectiveAt: DateTime.utc(2026, 12, 1),
              source: 'manual',
              note: 'settings test',
            ),
          ],
          usdToLbpRate: 90000,
          priceDisplayMode: 'multiple',
          priceDisplayCurrencies: const ['USD', 'LBP'],
          defaultProductCurrency: 'LBP',
          defaultSaleInvoiceCurrency: 'USD',
          defaultSalePaymentCurrency: 'LBP',
          priceStorageDecimals: 5,
          documentNumbering: const DocumentNumberingSettings(
            invoicePrefix: 'ALI-',
            quotePrefix: 'QUO-X-',
            purchasePrefix: 'PO-X-',
            deliveryNotePrefix: 'DN-X-',
            returnPrefix: 'RET-X-',
          ),
        );
        await store.runtime.updateStoreProfile(profile);
        await store.runtime.reloadAllAfterDatabaseChange();

        final saved = store.runtime.profile;
        expect(saved.name, 'Updated Store');
        expect(saved.tradeName, 'Updated Trade Name');
        expect(saved.legalName, 'Updated Legal Name');
        expect(saved.vatNumber, 'VAT-100');
        expect(saved.taxRegistrationNumber, 'TAX-200');
        expect(saved.commercialRegisterNumber, 'CR-300');
        expect(saved.logoDataBase64, 'cG5nLWRhdGE=');
        expect(saved.logoFileName, 'updated-logo.png');
        expect(saved.logoMimeType, 'image/png');
        expect(saved.branches, hasLength(2));
        expect(saved.branches.first.name, 'Main Updated');
        expect(saved.branches.last.id, 'branch-north');
        expect(saved.baseCurrency, 'LBP');
        expect(saved.currencyByCode('LBP').isBase, isTrue);
        expect(saved.exchangeRateForDate(
          'USD',
          'LBP',
          effectiveAt: DateTime.utc(2026, 12, 31),
        )?.rate, 90000);
        expect(saved.priceDisplayMode, 'multiple');
        expect(saved.priceDisplayCurrencies, ['USD', 'LBP']);
        expect(saved.defaultProductCurrency, 'LBP');
        expect(saved.defaultSaleInvoiceCurrency, 'USD');
        expect(saved.defaultSalePaymentCurrency, 'LBP');
        expect(saved.priceStorageDecimals, 5);
        expect(saved.documentNumbering.invoicePrefix, 'ALI-');
        expect(saved.documentNumbering.returnPrefix, 'RET-X-');
      },
    );

    test('scanner feedback settings roll back together on a failed write',
        () async {
      final db = SqliteMigrationManager.database!;
      const soundKey = 'barcode_feedback_sound_enabled_v1';
      const vibrationKey = 'barcode_feedback_vibration_enabled_v1';
      const volumeKey = 'barcode_feedback_volume_v1';
      const trigger = 'audit_fail_barcode_feedback_volume';

      const before = BarcodeFeedbackSettings(
        soundEnabled: true,
        vibrationEnabled: true,
        volume: 0.85,
      );
      await BarcodeFeedbackService.saveSettings(before);

      Future<Map<String, String>> readSettings(String table) async {
        final rows = await db.customSelect(
          'SELECT key, value FROM $table WHERE key IN (?, ?, ?)',
          variables: <Variable<Object>>[
            const Variable<String>(soundKey),
            const Variable<String>(vibrationKey),
            const Variable<String>(volumeKey),
          ],
        ).get();
        return <String, String>{
          for (final row in rows)
            row.data['key'] as String: row.data['value'] as String,
        };
      }

      const preimage = <String, String>{
        soundKey: 'true', vibrationKey: 'true', volumeKey: '0.85',
      };
      expect(await readSettings('settings'), preimage);
      expect(await readSettings('local_key_values'), preimage);
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON settings
        WHEN NEW.key = '$volumeKey'
        BEGIN SELECT RAISE(ABORT, 'injected barcode feedback write failure'); END;
      ''');

      try {
        await expectLater(
          BarcodeFeedbackService.saveSettings(const BarcodeFeedbackSettings(
            soundEnabled: false,
            vibrationEnabled: false,
            volume: 0.2,
          )),
          throwsA(anything),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
      expect(await readSettings('settings'), preimage);
      expect(await readSettings('local_key_values'), preimage);
      expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().volume, 0.85);
      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
      expect(BarcodeFeedbackService.loadSettings().volume, 0.85);

      await BarcodeFeedbackService.saveSettings(const BarcodeFeedbackSettings(
        soundEnabled: false, vibrationEnabled: false, volume: 0.2,
      ));
      const postimage = <String, String>{
        soundKey: 'false', vibrationKey: 'false', volumeKey: '0.20',
      };
      expect(await readSettings('settings'), postimage);
      expect(await readSettings('local_key_values'), postimage);
      expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
      expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isFalse);
      expect(BarcodeFeedbackService.loadSettings().volume, 0.2);
    });

    test('store profile and outbox roll back together on event failure',
        () async {
      final db = SqliteMigrationManager.database!;
      const trigger = 'audit_fail_store_profile_outbox';
      await store.sync.ensureLoaded();
      final before = store.runtime.profile;
      final beforeMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      final next = before.copyWith(
        name: 'Committed profile',
        printSettings: before.printSettings.copyWith(
          printSalesInvoiceAfterSave:
              !before.printSettings.printSalesInvoiceAfterSave,
        ),
        allowNegativeStock: !before.allowNegativeStock,
        allowNegativeCashBalance: !before.allowNegativeCashBalance,
      );
      final beforeRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      final beforeEvents = store.sync.changes
          .where((change) => change.entityType == 'store_profile')
          .length;
      final beforeDurableEvents = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
      ).getSingle()).data['n'] as int;
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'store_profile'
        BEGIN SELECT RAISE(ABORT, 'injected profile outbox failure'); END;
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(next),
          throwsA(anything),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final afterRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      final afterMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      expect(afterRaw, beforeRaw);
      expect(afterMirror, beforeMirror);
      expect(store.runtime.profile.name, before.name);
      expect(
        store.runtime.profile.printSettings.printSalesInvoiceAfterSave,
        before.printSettings.printSalesInvoiceAfterSave,
      );
      expect(store.runtime.profile.allowNegativeStock, before.allowNegativeStock);
      expect(store.runtime.profile.allowNegativeCashBalance,
          before.allowNegativeCashBalance);
      expect(AccountingService.allowNegativeCashBalance,
          before.allowNegativeCashBalance);
      expect(AccountingService.allowNegativeCashBalance,
          before.allowNegativeCashBalance);
      expect(
        store.sync.changes
            .where((change) => change.entityType == 'store_profile')
            .length,
        beforeEvents,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
        ).getSingle()).data['n'],
        beforeDurableEvents,
      );

      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      await store.runtime.updateStoreProfile(next);
      final successRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'] as String;
      final successMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      expect(successMirror, successRaw);
      final saved = jsonDecode(successRaw) as Map<String, dynamic>;
      expect(saved['name'], next.name);
      expect(
        (saved['printSettings'] as Map<String, dynamic>)[
            'printSalesInvoiceAfterSave'],
        next.printSettings.printSalesInvoiceAfterSave,
      );
      expect(saved['allowNegativeStock'], next.allowNegativeStock);
      expect(saved['allowNegativeCashBalance'], next.allowNegativeCashBalance);
      expect(store.runtime.profile.name, next.name);
      expect(store.runtime.profile.printSettings.printSalesInvoiceAfterSave,
          next.printSettings.printSalesInvoiceAfterSave);
      expect(store.runtime.profile.allowNegativeStock, next.allowNegativeStock);
      expect(store.runtime.profile.allowNegativeCashBalance,
          next.allowNegativeCashBalance);
      expect(AccountingService.allowNegativeCashBalance,
          next.allowNegativeCashBalance);
      expect(
        store.sync.changes
            .where((change) => change.entityType == 'store_profile')
            .length,
        beforeEvents + 1,
      );
      final committedChange = store.sync.changes.lastWhere(
        (change) => change.entityType == 'store_profile',
      );
      final durableEventIds = await db.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'store_profile'",
      ).get();
      expect(durableEventIds.any((row) => row.data['id'] == committedChange.id),
          isTrue);
      final durableQueue = await db.customSelect(
        'SELECT change_id FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(committedChange.id)],
      ).get();
      if (store.sync.queue.any((item) => item.changeId == committedChange.id)) {
        expect(durableQueue, isNotEmpty);
      } else {
        expect(committedChange.isSynced, isTrue);
        expect(durableQueue, isEmpty);
      }
      expect(
        durableEventIds.length,
        (beforeDurableEvents) + 1,
      );
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.profile.name, next.name);
      expect(store.runtime.profile.printSettings.printSalesInvoiceAfterSave,
          next.printSettings.printSalesInvoiceAfterSave);
      expect(store.runtime.profile.allowNegativeStock, next.allowNegativeStock);
      expect(store.runtime.profile.allowNegativeCashBalance,
          next.allowNegativeCashBalance);
      expect(AccountingService.allowNegativeCashBalance,
          next.allowNegativeCashBalance);
    });

    test('device name and sync event roll back together on event failure',
        () async {
      final db = SqliteMigrationManager.database!;
      const trigger = 'audit_fail_device_name_outbox';
      await store.sync.ensureLoaded();
      await store.runtime.updateAppIdentityDuringSetup(
        store.runtime.identity.copyWith(
          deviceToken: 'audit-device-secret',
          recoveryKey: 'AUDIT-RECOVERY-KEY',
        ),
      );
      final before = store.runtime.identity;
      final beforeRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'];
      final beforeMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'];
      final beforeEvents = store.sync.changes
          .where((change) => change.entityType == 'app_identity')
          .length;
      final beforeDurableEvents = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'app_identity'",
      ).getSingle()).data['n'];
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'app_identity'
        BEGIN SELECT RAISE(ABORT, 'injected identity outbox failure'); END;
      ''');

      try {
        await expectLater(
          store.runtime.updateDeviceName('Uncommitted device name'),
          throwsA(anything),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final afterRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'];
      final afterMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'];
      expect(afterRaw, beforeRaw);
      expect(afterMirror, beforeMirror);
      expect(store.runtime.identity.deviceName, before.deviceName);
      expect(
        store.sync.changes
            .where((change) => change.entityType == 'app_identity')
            .length,
        beforeEvents,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'app_identity'",
        ).getSingle()).data['n'],
        beforeDurableEvents,
      );

      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      await store.runtime.updateDeviceName('Committed device name');
      final successRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'] as String;
      final successMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle()).data['value'];
      expect(successMirror, successRaw);
      final saved = jsonDecode(successRaw) as Map<String, dynamic>;
      expect(saved['deviceName'], 'Committed device name');
      expect(saved.containsKey('deviceToken'), isFalse);
      expect(saved.containsKey('recoveryKey'), isFalse);
      expect(store.runtime.identity.deviceName, 'Committed device name');
      expect(store.runtime.identity.deviceToken, 'audit-device-secret');
      expect(store.runtime.identity.recoveryKey, 'AUDIT-RECOVERY-KEY');
      expect(
        LocalDatabaseService.getSecureString('app_identity_device_token_v1'),
        'audit-device-secret',
      );
      expect(
        LocalDatabaseService.getSecureString('app_identity_recovery_key_v1'),
        'AUDIT-RECOVERY-KEY',
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'app_identity'",
        ).getSingle()).data['n'],
        (beforeDurableEvents as int) + 1,
      );
      final identitySyncPayload = await db.customSelect(
        'SELECT payload_json FROM sync_events WHERE entity_type = ? ORDER BY rowid DESC LIMIT 1',
        variables: <Variable<Object>>[
          const Variable<String>('app_identity'),
        ],
      ).getSingle();
      final syncIdentity = jsonDecode(
        identitySyncPayload.data['payload_json'] as String,
      ) as Map<String, dynamic>;
      expect(syncIdentity.containsKey('deviceToken'), isFalse);
      expect(syncIdentity.containsKey('recoveryKey'), isFalse);
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.identity.deviceName, 'Committed device name');
      expect(store.runtime.identity.deviceToken, 'audit-device-secret');
      expect(store.runtime.identity.recoveryKey, 'AUDIT-RECOVERY-KEY');
    });

    test('Host transfer request and outbox roll back together on event failure',
        () async {
      final db = SqliteMigrationManager.database!;
      const trigger = 'audit_fail_host_transfer_outbox';
      await store.sync.ensureLoaded();
      final identity = store.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
        hostDeviceId: 'audit-host',
        activeSyncTransport: 'lan',
      );
      await store.runtime.updateAppIdentityDuringSetup(identity);
      const previousRequest = '{"requestingDeviceId":"previous","status":"pending"}';
      await LocalDatabaseService.setString(
        'host_transfer_request_v1',
        previousRequest,
      );
      final beforeDurableEvents = (await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'host_transfer'",
      ).getSingle()).data['n'];
      final requestMirrorBefore = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'host_transfer_request_v1'",
      ).getSingle()).data['value'];
      final beforeEvents = store.sync.changes
          .where((change) => change.entityType == 'host_transfer')
          .length;
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'host_transfer' AND NEW.operation = 'request'
        BEGIN SELECT RAISE(ABORT, 'injected transfer outbox failure'); END;
      ''');

      try {
        await expectLater(store.sync.requestHostTransfer(), throwsA(anything));
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final storedRequest = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'host_transfer_request_v1'",
      ).get();
      expect(storedRequest.single.data['value'], previousRequest);
      final requestMirrorAfter = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'host_transfer_request_v1'",
      ).getSingle()).data['value'];
      expect(requestMirrorAfter, requestMirrorBefore);
      expect(
        store.sync.changes
            .where((change) => change.entityType == 'host_transfer')
            .length,
        beforeEvents,
      );
      expect(
        (await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'host_transfer'",
        ).getSingle()).data['n'],
        beforeDurableEvents,
      );

      await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
      await store.sync.requestHostTransfer(reason: 'successful retry');
      final committedRequest = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'host_transfer_request_v1'",
      ).getSingle()).data['value'] as String;
      final committedMirror = (await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'host_transfer_request_v1'",
      ).getSingle()).data['value'];
      expect(committedMirror, committedRequest);
      final decodedRequest = jsonDecode(committedRequest) as Map<String, dynamic>;
      expect(decodedRequest['reason'], 'successful retry');
      expect(decodedRequest['status'], 'pending');
      final committedChange = store.sync.changes.lastWhere(
        (change) => change.entityType == 'host_transfer',
      );
      final durableEvent = await db.customSelect(
        'SELECT id FROM sync_events WHERE entity_type = ? AND entity_id = ? AND operation = ?',
        variables: <Variable<Object>>[
          const Variable<String>('host_transfer'),
          Variable<String>(store.sync.deviceId),
          const Variable<String>('request'),
        ],
      ).get();
      expect(durableEvent.any((row) => row.data['id'] == committedChange.id), isTrue);
      final durableQueue = await db.customSelect(
        'SELECT change_id FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(committedChange.id)],
      ).get();
      if (store.sync.queue.any((item) => item.changeId == committedChange.id)) {
        expect(durableQueue, isNotEmpty);
      } else {
        expect(committedChange.isSynced, isTrue);
        expect(durableQueue, isEmpty);
      }
    });

    test('Google Drive scalar settings commit together on write failure',
        () async {
      final db = SqliteMigrationManager.database!;
      const trigger = 'audit_fail_drive_monthly_setting';
      final before = await GoogleDriveBackupService.loadSettings();
      await GoogleDriveBackupService.saveSettings(before);
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON settings
        WHEN NEW.key = 'google_drive_backup_monthly_count_v1'
        BEGIN SELECT RAISE(ABORT, 'injected Drive setting failure'); END;
      ''');

      try {
        await expectLater(
          GoogleDriveBackupService.saveSettings(before.copyWith(
            enabled: !before.enabled,
            clientId: 'uncommitted-client',
            folderId: 'uncommitted-folder',
            dailyCount: before.dailyCount == 1 ? 2 : 1,
          )),
          throwsA(anything),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final after = await GoogleDriveBackupService.loadSettings();
      expect(after.enabled, before.enabled);
      expect(after.clientId, before.clientId);
      expect(after.folderId, before.folderId);
      expect(after.dailyCount, before.dailyCount);
      expect(after.monthlyCount, before.monthlyCount);
    });

    test(
      'device-name update normalizes, persists, and records the change',
      () async {
        await store.sync.ensureLoaded();
        await store.runtime.updateDeviceName('  Front   Cash   Register  ');

        expect(store.runtime.identity.deviceName, 'Front Cash Register');
        final change = store.sync.changes.lastWhere(
          (item) => item.entityType == 'app_identity',
        );
        expect(change.payload['deviceName'], 'Front Cash Register');

        await store.runtime.reloadAllAfterDatabaseChange();
        expect(store.runtime.identity.deviceName, 'Front Cash Register');

        await expectLater(
          store.runtime.updateDeviceName('   '),
          throwsA(isA<ArgumentError>()),
        );
        expect(store.runtime.identity.deviceName, 'Front Cash Register');
      },
    );

    test('keyboard shortcut changes persist and reset to defaults', () async {
      final defaults = SaleShortcutSettings.defaults();
      expect(
        defaults.isSaleKeyUsedByAnotherAction(
          'F2',
          SaleShortcutAction.holdCart,
        ),
        isTrue,
      );

      final updated = defaults.copyWithSaleActionKey(
        SaleShortcutAction.searchProduct,
        'F6',
      );
      await updated.save();
      expect(
        SaleShortcutSettings.load()
            .keyForSaleAction(SaleShortcutAction.searchProduct),
        'F6',
      );

      await SaleShortcutSettings.defaults().save();
      expect(
        SaleShortcutSettings.load()
            .keyForSaleAction(SaleShortcutAction.searchProduct),
        'F2',
      );
    });

    test('barcode feedback preferences persist with bounded volume', () async {
      final bounded = BarcodeFeedbackSettings.defaults.copyWith(volume: 1.5);
      expect(bounded.volume, 1);

      const configured = BarcodeFeedbackSettings(
        soundEnabled: false,
        vibrationEnabled: true,
        volume: 0.37,
      );
      await BarcodeFeedbackService.saveSettings(configured);

      final restored = BarcodeFeedbackService.loadSettings();
      expect(restored.soundEnabled, isFalse);
      expect(restored.vibrationEnabled, isTrue);
      expect(restored.volume, 0.37);
    });

    test(
      'settings UI routes profile, identity, cash, shortcut, and scanner controls',
      () {
        final source = readSettingsPageImplementationSource();

        expect(source, contains('profile.copyWith(branches: nextBranches)'));
        expect(source, contains('if (name.isEmpty) return;'));
        expect(source, contains('id: branch?.id ??'));
        expect(source, contains('tradeName: tradeNameController.text.trim()'));
        expect(source, contains('legalName: legalNameController.text.trim()'));
        expect(source, contains('country: countryController.text.trim()'));
        expect(source, contains('logoDataBase64: logoDataBase64'));
        expect(source, contains('const maxLogoBytes = 2 * 1024 * 1024'));
        expect(source, contains('currency: baseCurrency'));
        expect(source, contains('defaultSaleInvoiceCurrency: defaultSaleInvoiceCurrency'));
        expect(source, contains('code.length != 3'));
        expect(source, contains('rate: parsedRate'));
        expect(source, contains('if (parsedRate <= 0 || fromCurrency == toCurrency) return;'));
        expect(source, contains('DocumentNumberingSettings('));
        expect(source, contains('invoicePrefix: invoiceController.text.trim().isEmpty'));
        expect(source, contains('store.runtime.updateStoreProfile(profile)'));
        expect(source, contains('store.runtime.updateStoreProfile(result)'));
        expect(source, contains('store.runtime.updateDeviceName(result)'));
        expect(source, contains('isSaleKeyUsedByAnotherAction'));
        expect(source, contains('SaleShortcutSettings.defaults()'));
        expect(source, contains('BarcodeFeedbackService.saveSettings(value)'));
        expect(source, contains('BarcodeFeedbackService.play(force: true)'));
        expect(source, contains('requirePermission(AppPermission.cashBoxManage)'));
        expect(source, contains('AccountingService.linkCashDrawerToDevice'));
        expect(source, contains('AccountingService.unlinkCashDrawerFromDevice'));
      },
    );
  });
}
