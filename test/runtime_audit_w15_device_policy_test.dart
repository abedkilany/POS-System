import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/print_service.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<double> _openDeficit(String productId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COALESCE(SUM(quantity_open), 0) AS n FROM inventory_stock_deficits WHERE product_id = ? AND status = 'open'",
    variables: <Variable<Object>>[Variable<String>(productId)],
  ).getSingle();
  return (row.data['n'] as num).toDouble();
}

Future<void> _useSettingsReader(AppStore store, {bool canView = true}) async {
  final grants = canView ? <String>{AppPermission.settingsView} : <String>{};
  await store.security.applySessionUser(
    activeUser: store.security.activeUser!.copyWith(
      roleId: 'w15-settings-reader',
      extraPermissions: grants,
    ),
    currentRole: 'Settings reader',
    permissions: grants,
    rememberLogin: false,
  );
  expect(store.security.hasPermission(AppPermission.settingsView), canView);
  expect(store.security.hasPermission(AppPermission.settingsManage), isFalse);
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  test('AUD-T01C-W15-001 device identity normalizes, persists, and sync-records once',
    // Pair case IDs: AUD-T01C-W15-012, AUD-T01C-W15-014, AUD-T01C-W15-015, AUD-T01C-W15-016
    () async {
    await store.sync.ensureLoaded();
    final before = store.sync.changes.where((c) => c.entityType == 'app_identity').length;
    await store.runtime.updateDeviceName('  Front   Cash   Register  ');
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
    expect(store.sync.changes.where((c) => c.entityType == 'app_identity'), hasLength(before + 1));
    expect(store.sync.changes.lastWhere((c) => c.entityType == 'app_identity').payload['deviceName'], 'Front Cash Register');
    await store.runtime.updateDeviceName('Front Cash Register');
    expect(store.sync.changes.where((c) => c.entityType == 'app_identity'), hasLength(before + 1));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
    await expectLater(store.runtime.updateDeviceName('  '), throwsA(isA<ArgumentError>()));
    await expectLater(store.runtime.updateDeviceName('x' * 61), throwsA(isA<ArgumentError>()));
    expect(store.runtime.identity.deviceName, 'Front Cash Register');
  });

  test('AUD-T01C-W15-002 settings permission denies device name and profile writes',
    // Pair case IDs: AUD-T01C-W15-013, AUD-T01C-W15-043
    () async {
    await _useSettingsReader(store, canView: false);
    final oldName = store.runtime.identity.deviceName;
    final oldProfile = store.runtime.profile;
    await expectLater(store.runtime.updateDeviceName('Denied device'), throwsA(anything));
    await expectLater(store.runtime.updateStoreProfile(oldProfile.copyWith(allowNegativeStock: !oldProfile.allowNegativeStock)), throwsA(anything));
    await expectLater(store.runtime.updateStoreProfile(oldProfile.copyWith(allowNegativeCashBalance: !oldProfile.allowNegativeCashBalance)), throwsA(anything));
    await expectLater(store.runtime.updateStoreProfile(oldProfile.copyWith(printSettings: oldProfile.printSettings.copyWith(showOptionsBeforePrint: !oldProfile.printSettings.showOptionsBeforePrint))), throwsA(anything));
    expect(store.runtime.identity.deviceName, oldName);
    expect(store.runtime.profile.allowNegativeStock, oldProfile.allowNegativeStock);
  });

  test('AUD-T01C-W15-003 negative stock policy controls sale admission and deficit accounting', () async {
    await store.catalog.addOrUpdateProduct(support.phase5Product(id: 'w15-policy', code: 'W15-POL', stock: 0, price: 10, cost: 4));
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false));
    final beforeSales = store.commerce.sales.length;
    await expectLater(store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy', productName: 'Policy item', quantity: 1, unitPrice: 10)]), throwsA(anything));
    expect(store.commerce.sales, hasLength(beforeSales));
    expect(await store.inventory.totalStockFromSqlite('w15-policy'), 0);

    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    await store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy', productName: 'Policy item', quantity: 1, unitPrice: 10)]);
    expect(store.commerce.sales, hasLength(beforeSales + 1));
    expect(await _openDeficit('w15-policy'), 1);
  });

  test('AUD-T01C-W15-004 policy changes govern later operations and survive reload',
    // Pair case IDs: AUD-T01C-W15-018
    () async {
    await store.catalog.addOrUpdateProduct(support.phase5Product(id: 'w15-policy-reload', code: 'W15-R', stock: 0, price: 10, cost: 4));
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.profile.allowNegativeStock, isTrue);
    await store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy-reload', productName: 'Policy item', quantity: 2, unitPrice: 10)]);
    expect(await _openDeficit('w15-policy-reload'), 2);
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false));
    await expectLater(store.commerce.createSale(customerId: 'w15-c', customerName: 'Customer', paymentMethod: 'Credit', paymentStatus: 'credit', items: const [SaleItem(productId: 'w15-policy-reload', productName: 'Policy item', quantity: 1, unitPrice: 10)]), throwsA(anything));
    expect(await _openDeficit('w15-policy-reload'), 2);
  });

  test('AUD-T01C-W15-005 retries and concurrent policy edits leave one persisted final setting',
    // Pair case IDs: AUD-T01C-W15-017
    () async {
    final profile = store.runtime.profile;
    await store.runtime.updateStoreProfile(profile.copyWith(allowNegativeStock: true));
    final changeCount = store.sync.changes.where((c) => c.entityType == 'store_profile').length;
    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true));
    expect(store.sync.changes.where((c) => c.entityType == 'store_profile'), hasLength(changeCount + 1));
    await Future.wait([
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: false)),
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeStock: true)),
    ]);
    final persisted = store.runtime.profile.allowNegativeStock;
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.profile.allowNegativeStock, persisted);
    expect(store.sync.changes.where((c) => c.entityType == 'store_profile').length, greaterThan(changeCount + 1));
  });

  test('AUD-T01C-W15-006 shortcut and barcode preferences retain independent bounded values',
    // Pair case IDs: AUD-T01C-W15-019, AUD-T01C-W15-048, AUD-T01C-W15-049, AUD-T01C-W15-050, AUD-T01C-W15-053, AUD-T01C-W15-054
    () async {
    await _useSettingsReader(store);
    final defaults = SaleShortcutSettings.defaults();
    final updated = defaults.copyWithSaleActionKey(SaleShortcutAction.searchProduct, 'F6');
    await updated.save();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F6');
    await SaleShortcutSettings.defaults().save();
    await Future.wait([
      SaleShortcutSettings.defaults().save(),
      SaleShortcutSettings.defaults().save(),
    ]);
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F2');

    final bounded = BarcodeFeedbackSettings.defaults.copyWith(volume: 1.5);
    expect(bounded.volume, 1);
    const configured = BarcodeFeedbackSettings(soundEnabled: false, vibrationEnabled: true, volume: 0.37);
    await BarcodeFeedbackService.saveSettings(configured);
    await Future.wait([
      BarcodeFeedbackService.saveSettings(configured),
      BarcodeFeedbackService.saveSettings(configured),
    ]);
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
    expect(BarcodeFeedbackService.loadSettings().vibrationEnabled, isTrue);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.37);
    expect(await BarcodeFeedbackService.play(force: true), isFalse);
  });

  test('AUD-T01C-W15-007 cash drawer links are exclusive, validated and persist through reload',
    // Pair case IDs: AUD-T01C-W15-021, AUD-T01C-W15-022, AUD-T01C-W15-023, AUD-T01C-W15-024, AUD-T01C-W15-025, AUD-T01C-W15-026, AUD-T01C-W15-027, AUD-T01C-W15-028
    () async {
    await AccountingService.createCashLocation(name: 'Front drawer', type: 'cash_drawer', code: 'W15-FRONT', storeId: store.runtime.identity.storeId, branchId: store.runtime.identity.branchId);
    await AccountingService.createCashLocation(name: 'Backup drawer', type: 'cash_drawer', code: 'W15-BACKUP', storeId: store.runtime.identity.storeId, branchId: store.runtime.identity.branchId);
    final front = (await SqliteMigrationManager.database!.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-FRONT'").getSingle()).data['id'].toString();
    final backup = (await SqliteMigrationManager.database!.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-BACKUP'").getSingle()).data['id'].toString();

    await AccountingService.linkCashDrawerToDevice(cashLocationId: front, deviceId: ' device-w15 ', branchId: ' branch-w15 ');
    await AccountingService.linkCashDrawerToDevice(cashLocationId: backup, deviceId: 'device-w15', branchId: 'branch-w15');
    await AccountingService.linkCashDrawerToDevice(cashLocationId: backup, deviceId: 'device-w15', branchId: 'branch-w15');
    final first = await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(front)]).getSingle();
    final second = await SqliteMigrationManager.database!.customSelect('SELECT device_id, branch_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle();
    expect(first.data['device_id'], '');
    expect(second.data['device_id'], 'device-w15');
    expect(second.data['branch_id'], 'branch-w15');
    expect((await SqliteMigrationManager.database!.customSelect("SELECT COUNT(*) AS n FROM cash_locations WHERE device_id = 'device-w15'").getSingle()).data['n'], 1);
    await store.runtime.reloadAllAfterDatabaseChange();
    expect((await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle()).data['device_id'], 'device-w15');
    await Future.wait([
      AccountingService.linkCashDrawerToDevice(cashLocationId: front, deviceId: 'device-w15'),
      AccountingService.linkCashDrawerToDevice(cashLocationId: backup, deviceId: 'device-w15'),
    ]);
    expect((await SqliteMigrationManager.database!.customSelect("SELECT COUNT(*) AS n FROM cash_locations WHERE device_id = 'device-w15'").getSingle()).data['n'], 1);
    await AccountingService.linkCashDrawerToDevice(cashLocationId: backup, deviceId: 'device-w15');

    await expectLater(AccountingService.linkCashDrawerToDevice(cashLocationId: '', deviceId: 'device-w15'), throwsA(isA<ArgumentError>()));
    await expectLater(AccountingService.linkCashDrawerToDevice(cashLocationId: backup, deviceId: ''), throwsA(isA<ArgumentError>()));
    final stillLinked = await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle();
    expect(stillLinked.data['device_id'], 'device-w15');

    await AccountingService.unlinkCashDrawerFromDevice(deviceId: '');
    expect((await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle()).data['device_id'], 'device-w15');
    await Future.wait([
      AccountingService.unlinkCashDrawerFromDevice(deviceId: ' device-w15 '),
      AccountingService.unlinkCashDrawerFromDevice(deviceId: ' device-w15 '),
    ]);
    await store.runtime.reloadAllAfterDatabaseChange();
    final afterUnlink = await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle();
    expect(afterUnlink.data['device_id'], '');
    await AccountingService.unlinkCashDrawerFromDevice(deviceId: 'device-w15');
    expect((await SqliteMigrationManager.database!.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(backup)]).getSingle()).data['device_id'], '');
  });

  test('AUD-T01C-W15-008 negative-cash setting gates the real cash outflow policy hook',
    // Pair case IDs: AUD-T01C-W15-029, AUD-T01C-W15-030, AUD-T01C-W15-031, AUD-T01C-W15-032, AUD-T01C-W15-071, AUD-T01C-W15-072
    () async {
    await store.sync.ensureLoaded();
    await AccountingService.createCashLocation(name: 'Policy drawer', type: 'cash_drawer', code: 'W15-CASH', storeId: store.runtime.identity.storeId, branchId: store.runtime.identity.branchId);
    final drawerId = (await SqliteMigrationManager.database!.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-CASH'").getSingle()).data['id'].toString();
    await AccountingService.recordOpeningCashLocationBalance(cashLocationId: drawerId, amount: 10, storeId: store.runtime.identity.storeId, branchId: store.runtime.identity.branchId);

    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeCashBalance: false));
    final firstSync = store.sync.changes.lastWhere((c) => c.entityType == 'store_profile');
    expect(firstSync.payload['allowNegativeCashBalance'], isFalse);
    // AUD-T01C-M02-W2-SET-015-SYNC: verify the durable local sync envelope,
    // separately from the in-memory change projection.
    final durableSync = await SqliteMigrationManager.database!.customSelect(
      'SELECT entity_type, entity_id, operation, payload_json '
      'FROM sync_events WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(firstSync.id)],
    ).getSingle();
    expect(durableSync.read<String>('entity_type'), 'store_profile');
    expect(durableSync.read<String>('entity_id'), 'store');
    expect(durableSync.read<String>('operation'), 'update');
    expect(
      (jsonDecode(durableSync.read<String>('payload_json'))
          as Map<String, dynamic>)['allowNegativeCashBalance'],
      isFalse,
    );
    final pendingEnvelopeCount = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
      variables: <Variable<Object>>[Variable<String>(firstSync.id)],
    ).getSingle();
    final queuedEnvelopeCount = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
      variables: <Variable<Object>>[Variable<String>(firstSync.id)],
    ).getSingle();
    expect(
      pendingEnvelopeCount.read<int>('n'),
      firstSync.isSynced ? 0 : 1,
    );
    expect(
      queuedEnvelopeCount.read<int>('n'),
      firstSync.isSynced ? 0 : 1,
    );
    final durablePolicyRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    final durablePolicy =
        jsonDecode(durablePolicyRow.read<String>('value')) as Map<String, dynamic>;
    expect(durablePolicy['allowNegativeCashBalance'], isFalse);
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(AccountingService.allowNegativeCashBalance, isFalse);
    await expectLater(AccountingService.ensureCashOutflowAllowed(cashLocationId: drawerId, amount: 25), throwsStateError);

    await store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeCashBalance: true));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(AccountingService.allowNegativeCashBalance, isTrue);
    await AccountingService.ensureCashOutflowAllowed(cashLocationId: drawerId, amount: 25);

    // AUD-T01C-M02-W2-SET-015-CONCURRENCY: preserve both overlapping
    // profile intents and compare the final owner state with SQLite.
    final concurrentEventCount = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT COUNT(*) AS n FROM sync_events "
      "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
      "AND operation = 'update'",
    ).getSingle();
    await Future.wait([
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeCashBalance: false)),
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(allowNegativeCashBalance: true)),
    ]);
    final finalPolicy = store.runtime.profile.allowNegativeCashBalance;
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.profile.allowNegativeCashBalance, finalPolicy);
    expect(AccountingService.allowNegativeCashBalance, finalPolicy);
    final concurrentProfileRow = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    final concurrentProfile =
        jsonDecode(concurrentProfileRow.read<String>('value'))
            as Map<String, dynamic>;
    expect(concurrentProfile['allowNegativeCashBalance'], finalPolicy);
    final concurrentEvents = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT payload_json FROM sync_events "
      "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
      "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
    ).get();
    expect(concurrentEvents, hasLength(2));
    final concurrentValues = concurrentEvents
        .map((event) => (jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>)['allowNegativeCashBalance'])
        .toSet();
    expect(concurrentValues, <bool>{false, true});
    expect(
      (await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle()).read<int>('n') - concurrentEventCount.read<int>('n'),
      2,
    );
  });

  test(
    'AUD-T01C-M02-W2-SET-015-INVALID malformed persisted cash policy falls back to denial',
    () async {
      await store.sync.ensureLoaded();
      await AccountingService.createCashLocation(
        name: 'Malformed policy drawer',
        type: 'cash_drawer',
        code: 'W2-MALFORMED-CASH',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      final cash = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'W2-MALFORMED-CASH'",
      ).getSingle();
      final cashId = cash.read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: cashId,
        amount: 10,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      await store.runtime.updateStoreProfile(
        store.runtime.profile.copyWith(allowNegativeCashBalance: true),
      );

      final profileRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final malformed = jsonDecode(profileRow.read<String>('value'))
          as Map<String, dynamic>;
      malformed['allowNegativeCashBalance'] = 'true';
      await SqliteMigrationManager.database!.customUpdate(
        "UPDATE settings SET value = ? WHERE key = 'store_profile_v5'",
        variables: <Variable<Object>>[
          Variable<String>(jsonEncode(malformed)),
        ],
      );
      await store.runtime.reloadAllAfterDatabaseChange();

      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      expect(AccountingService.allowNegativeCashBalance, isFalse);
      final persisted = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      expect(
        (jsonDecode(persisted.read<String>('value'))
            as Map<String, dynamic>)['allowNegativeCashBalance'],
        'true',
      );
      await expectLater(
        AccountingService.ensureCashOutflowAllowed(
          cashLocationId: cashId,
          amount: 25,
        ),
        throwsStateError,
      );
    },
  );

  test('AUD-T01C-W15-009 AUD-T01C-M02-W2-SET-012-PH-01 persisted invoice print settings select configured output',
    // Pair case IDs: AUD-T01C-W15-044, AUD-T01C-W15-045, AUD-T01C-W15-046, AUD-T01C-W15-073
    () async {
    await store.sync.ensureLoaded();
    const printer = PrintPrinterProfile(id: 'w15-printer', name: 'Receipt printer', url: 'usb://w15');
    const invoice = PrintDocumentSettings(format: PrintPaperFormats.mm80, printerId: 'w15-printer', directPrint: true, copies: 2);
    final printSettings = PrintSettings(showOptionsBeforePrint: false, printers: <PrintPrinterProfile>[printer], documents: const <String, PrintDocumentSettings>{PrintDocumentKeys.salesInvoice: invoice});
    await Future.wait([
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(printSettings: printSettings)),
      store.runtime.updateStoreProfile(store.runtime.profile.copyWith(printSettings: printSettings)),
    ]);
    await store.runtime.reloadAllAfterDatabaseChange();

    final selection = await PrintService.resolveSelection(context: null, profile: store.runtime.profile, documentKey: PrintDocumentKeys.salesInvoice, allowedFormats: PrintDocumentKeys.allowedFormatsFor(PrintDocumentKeys.salesInvoice));
    expect(selection.format, PrintPaperFormats.mm80);
    expect(selection.printerId, 'w15-printer');
    expect(selection.directPrint, isTrue);
    expect(selection.copies, 2);
    expect(store.sync.changes.lastWhere((c) => c.entityType == 'store_profile').payload['printSettings']['documents'][PrintDocumentKeys.salesInvoice]['printerId'], 'w15-printer');
    final mirroredProfileRow = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
    ).getSingle();
    final authoritativeProfileRow = await SqliteMigrationManager.database!
        .customSelect(
      "SELECT value FROM settings WHERE key = 'store_profile_v5'",
    ).getSingle();
    final mirroredProfile =
        jsonDecode(mirroredProfileRow.read<String>('value'))
            as Map<String, dynamic>;
    final authoritativeProfile =
        jsonDecode(authoritativeProfileRow.read<String>('value'))
            as Map<String, dynamic>;
    expect(authoritativeProfile, mirroredProfile);
    final mirroredPrintSettings =
        mirroredProfile['printSettings'] as Map<String, dynamic>;
    final mirroredInvoiceSettings =
        (mirroredPrintSettings['documents'] as Map<String, dynamic>)[
            PrintDocumentKeys.salesInvoice] as Map<String, dynamic>;
    expect(mirroredInvoiceSettings['format'], PrintPaperFormats.mm80);
    expect(mirroredInvoiceSettings['printerId'], 'w15-printer');
    expect(mirroredInvoiceSettings['directPrint'], isTrue);
    expect(mirroredInvoiceSettings['copies'], 2);
  });

  test('AUD-T01C-W15-010 locale and theme preferences round-trip across reloads',
    // Pair case IDs: AUD-T01C-W15-034, AUD-T01C-W15-035, AUD-T01C-W15-036, AUD-T01C-W15-039, AUD-T01C-W15-040, AUD-T01C-W15-041
    () async {
    await _useSettingsReader(store);
    await store.runtime.saveLocale(const Locale('ar'));
    await store.runtime.saveThemeMode(ThemeMode.dark);
    expect((await store.runtime.loadLocale()).languageCode, 'ar');
    expect(await store.runtime.loadThemeMode(), ThemeMode.dark);

    await Future.wait([
      store.runtime.saveLocale(const Locale('ar')),
      store.runtime.saveLocale(const Locale('ar')),
      store.runtime.saveThemeMode(ThemeMode.dark),
      store.runtime.saveThemeMode(ThemeMode.dark),
    ]);
    expect((await store.runtime.loadLocale()).languageCode, 'ar');
    expect(await store.runtime.loadThemeMode(), ThemeMode.dark);

    await store.runtime.saveLocale(const Locale('de'));
    expect((await store.runtime.loadLocale()).languageCode, 'en');
  });

  test('AUD-T01C-W15-011 forced barcode feedback test obeys saved sound preference without changing it',
    // Pair case IDs: AUD-T01C-W15-056
    () async {
    const disabled = BarcodeFeedbackSettings(soundEnabled: false, vibrationEnabled: false, volume: 0.42);
    await BarcodeFeedbackService.saveSettings(disabled);
    final before = BarcodeFeedbackService.loadSettings();
    final soundPlayed = await BarcodeFeedbackService.play(force: true);
    final after = BarcodeFeedbackService.loadSettings();

    expect(soundPlayed, isFalse);
    expect(after.soundEnabled, before.soundEnabled);
    expect(after.vibrationEnabled, before.vibrationEnabled);
    expect(after.volume, before.volume);
  });

  testWidgets('AUD-T01C-W15-012 settings-view user can change locale and theme through SettingsPage callbacks',
    // Pair case IDs: AUD-T01C-W15-057, AUD-T01C-W15-058, AUD-T01C-W15-059, AUD-T01C-W15-060
    (tester) async {
    await _useSettingsReader(store);
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var locale = const Locale('en');
    var theme = ThemeMode.light;
    await tester.pumpWidget(StatefulBuilder(builder: (context, setRootState) => MaterialApp(
      locale: locale,
      themeMode: theme,
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(body: SettingsPage(
        store: store,
        themeMode: theme,
        onLocaleChanged: (next) async { setRootState(() => locale = next); await store.runtime.saveLocale(next); },
        onThemeModeChanged: (next) async { setRootState(() => theme = next); await store.runtime.saveThemeMode(next); },
      )),
    )));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Dark'), 250, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(theme, ThemeMode.dark);
    expect(await store.runtime.loadThemeMode(), ThemeMode.dark);

    await tester.scrollUntilVisible(find.text('Arabic'), 250, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Arabic'));
    await tester.pumpAndSettle();
    expect(locale.languageCode, 'ar');
    expect((await store.runtime.loadLocale()).languageCode, 'ar');
    expect(find.text('اللغة'), findsOneWidget);
  });

  testWidgets('AUD-T01C-W15-013 device controls expose scanner test and gate drawer changes by permission',
    // Pair case IDs: AUD-T01C-W15-061, AUD-T01C-W15-062, AUD-T01C-W15-063, AUD-T01C-W15-064, AUD-T01C-W15-065
    (tester) async {
    await _useSettingsReader(store);
    const disabledFeedback = BarcodeFeedbackSettings(soundEnabled: false, vibrationEnabled: false, volume: 0.42);
    await BarcodeFeedbackService.saveSettings(disabledFeedback);
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(body: SettingsPage(store: store, themeMode: ThemeMode.light, onLocaleChanged: (_) {}, onThemeModeChanged: (_) {})),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();

    final drawerChoice = find.byType(DropdownButtonFormField<String>);
    expect(drawerChoice, findsOneWidget);
    expect(tester.widget<DropdownButtonFormField<String>>(drawerChoice).onChanged, isNull);
    final soundToggle = find.widgetWithText(SwitchListTile, 'Barcode sound');
    expect(soundToggle, findsOneWidget);
    await tester.tap(soundToggle);
    await tester.pumpAndSettle();
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isTrue);
    await tester.tap(soundToggle);
    await tester.pumpAndSettle();
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
    await tester.scrollUntilVisible(find.text('Test feedback'), 250, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Test feedback'));
    await tester.pumpAndSettle();
    expect(BarcodeFeedbackService.loadSettings().soundEnabled, isFalse);
    expect(BarcodeFeedbackService.loadSettings().volume, 0.42);
  });

  testWidgets('AUD-T01C-W15-014 keyboard shortcut UI rejects a duplicate key and restores defaults',
    // Pair case IDs: AUD-T01C-W15-066, AUD-T01C-W15-067, AUD-T01C-W15-068
    (tester) async {
    await _useSettingsReader(store);
    await SaleShortcutSettings.defaults().save();
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(body: SettingsPage(store: store, themeMode: ThemeMode.light, onLocaleChanged: (_) {}, onThemeModeChanged: (_) {})),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keyboard shortcuts'));
    await tester.pumpAndSettle();

    final searchAction = find.text('Search product').last;
    final searchDropdown = find.ancestor(of: searchAction, matching: find.byType(DropdownButtonFormField<String>));
    expect(searchDropdown, findsOneWidget);
    await tester.tap(searchDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('F1').last);
    await tester.pumpAndSettle();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F2');

    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F2');
  });

  testWidgets('AUD-T01C-W15-015 shortcut edit and reset change the sales search key',
    // Pair case IDs: AUD-T01C-W15-069, AUD-T01C-W15-070, AUD-T01C-W15-074
    (tester) async {
    await store.catalog.addOrUpdateProduct(support.phase5Product(id: 'w15-shortcut-product', code: 'W15-SHORT', stock: 1, price: 10, cost: 4));
    final customSearchShortcut = SaleShortcutSettings.defaults().copyWithSaleActionKey(SaleShortcutAction.searchProduct, 'F6');
    await Future.wait([customSearchShortcut.save(), customSearchShortcut.save()]);
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> showSalesPage() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
        supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
        home: Scaffold(body: SalesPage(store: store)),
      ));
      await tester.pumpAndSettle();
    }
    Future<void> pressSearchKey(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }
    final searchField = find.byWidgetPredicate((widget) => widget is TextField && widget.focusNode?.debugLabel == 'sale_product_search');

    await showSalesPage();
    await pressSearchKey(LogicalKeyboardKey.f6);
    expect(searchField, findsOneWidget);
    await pressSearchKey(LogicalKeyboardKey.escape);
    expect(searchField, findsNothing);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [AppLocalizations.delegate, GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      supportedLocales: const [Locale('en'), Locale('ar'), Locale('fr')],
      home: Scaffold(body: SettingsPage(store: store, themeMode: ThemeMode.light, onLocaleChanged: (_) {}, onThemeModeChanged: (_) {})),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keyboard shortcuts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F2');

    await showSalesPage();
    await pressSearchKey(LogicalKeyboardKey.f2);
    expect(searchField, findsOneWidget);
  });

  test('AUD-T01C-W15-016 concurrent device-name edits settle to one persisted requested name',
    // Pair case IDs: AUD-T01C-W15-075
    () async {
    await store.sync.ensureLoaded();
    final before = store.sync.changes.where((change) => change.entityType == 'app_identity').length;
    await Future.wait([
      store.runtime.updateDeviceName('Register North'),
      store.runtime.updateDeviceName('Register South'),
    ]);
    final afterWrites = store.runtime.identity.deviceName;
    expect(<String>{'Register North', 'Register South'}, contains(afterWrites));
    expect(store.sync.changes.where((change) => change.entityType == 'app_identity'), hasLength(before + 2));
    await store.runtime.reloadAllAfterDatabaseChange();
    expect(store.runtime.identity.deviceName, afterWrites);
  });

  test('AUD-T01C-W15-017 injected drawer write failures roll back link and unlink state',
    // Pair case IDs: AUD-T01C-W15-076, AUD-T01C-W15-077
    () async {
    await AccountingService.createCashLocation(name: 'Failure drawer A', type: 'cash_drawer', code: 'W15-FAIL-A');
    await AccountingService.createCashLocation(name: 'Failure drawer B', type: 'cash_drawer', code: 'W15-FAIL-B');
    final db = SqliteMigrationManager.database!;
    final first = (await db.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-FAIL-A'").getSingle()).data['id'].toString();
    final second = (await db.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-FAIL-B'").getSingle()).data['id'].toString();
    await AccountingService.linkCashDrawerToDevice(cashLocationId: first, deviceId: 'device-w15');
    await db.customStatement("CREATE TRIGGER w15_fail_link BEFORE UPDATE OF device_id ON cash_locations WHEN NEW.device_id = 'device-w15' AND NEW.branch_id = 'branch-fail' BEGIN SELECT RAISE(ABORT, 'injected link failure'); END");
    await expectLater(AccountingService.linkCashDrawerToDevice(cashLocationId: second, deviceId: 'device-w15', branchId: 'branch-fail'), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_link');
    expect((await db.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(first)]).getSingle()).data['device_id'], 'device-w15');
    expect((await db.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(second)]).getSingle()).data['device_id'], '');

    await db.customStatement("CREATE TRIGGER w15_fail_unlink BEFORE UPDATE OF device_id ON cash_locations WHEN OLD.device_id = 'device-w15' AND NEW.device_id = '' BEGIN SELECT RAISE(ABORT, 'injected unlink failure'); END");
    await expectLater(AccountingService.unlinkCashDrawerFromDevice(deviceId: 'device-w15'), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_unlink');
    expect((await db.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(first)]).getSingle()).data['device_id'], 'device-w15');
    expect((await db.customSelect('SELECT device_id FROM cash_locations WHERE id = ?', variables: <Variable<Object>>[Variable<String>(second)]).getSingle()).data['device_id'], '');
  });

  test('AUD-T01C-W15-018 injected single-key setting writes preserve prior values',
    // Pair case IDs: AUD-T01C-W15-078, AUD-T01C-W15-079, AUD-T01C-W15-080, AUD-T01C-W15-081
    () async {
    final db = SqliteMigrationManager.database!;
    await store.runtime.saveLocale(const Locale('en'));
    await store.runtime.saveThemeMode(ThemeMode.light);
    Future<void> failKey(String triggerName, String settingKey) async {
      await db.customStatement("CREATE TRIGGER $triggerName BEFORE INSERT ON settings WHEN NEW.key = '$settingKey' BEGIN SELECT RAISE(ABORT, 'injected preference failure'); END");
    }

    await failKey('w15_fail_locale', 'locale_v1');
    await expectLater(store.runtime.saveLocale(const Locale('ar')), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_locale');
    expect((await store.runtime.loadLocale()).languageCode, 'en');

    await failKey('w15_fail_theme', 'theme_mode_v1');
    await expectLater(store.runtime.saveThemeMode(ThemeMode.dark), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_theme');
    expect(await store.runtime.loadThemeMode(), ThemeMode.light);

    await SaleShortcutSettings.defaults().copyWithSaleActionKey(SaleShortcutAction.searchProduct, 'F6').save();
    await failKey('w15_fail_shortcuts', SaleShortcutSettings.storageKey);
    await expectLater(SaleShortcutSettings.defaults().copyWithSaleActionKey(SaleShortcutAction.searchProduct, 'F8').save(), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_shortcuts');
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F6');

    await failKey('w15_fail_shortcut_reset', SaleShortcutSettings.storageKey);
    await expectLater(SaleShortcutSettings.defaults().save(), throwsA(anything));
    await db.customStatement('DROP TRIGGER w15_fail_shortcut_reset');
    expect(SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct), 'F6');
  });

  test('AUD-T01C-W15-019 drawer link and unlink mutations enter the accounting sync delta',
    // Pair case IDs: AUD-T01C-W15-082, AUD-T01C-W15-083
    () async {
    await store.sync.ensureLoaded();
    Future<void> syncCapture = Future<void>.value();
    AccountingService.setMutationListener(() {
      store.notifyListeners();
      syncCapture = store.sync.recordPhase8AccountingMutationForSync();
    });
    await AccountingService.createCashLocation(name: 'Sync drawer', type: 'cash_drawer', code: 'W15-SYNC-DRAWER');
    await syncCapture;
    final db = SqliteMigrationManager.database!;
    final drawerId = (await db.customSelect("SELECT id FROM cash_locations WHERE code = 'W15-SYNC-DRAWER'").getSingle()).data['id'].toString();

    await AccountingService.linkCashDrawerToDevice(cashLocationId: drawerId, deviceId: 'device-sync-w15');
    await syncCapture;
    final linkedDelta = store.sync.changes.lastWhere((change) => change.entityType == 'cash_accounting_delta');
    final linkedRows = (linkedDelta.payload['collections'] as Map)['cashLocations'] as List;
    expect(linkedRows.any((row) => row['id'] == drawerId && row['device_id'] == 'device-sync-w15'), isTrue);

    await AccountingService.unlinkCashDrawerFromDevice(deviceId: 'device-sync-w15');
    await syncCapture;
    final unlinkedDelta = store.sync.changes.lastWhere((change) => change.entityType == 'cash_accounting_delta');
    final unlinkedRows = (unlinkedDelta.payload['collections'] as Map)['cashLocations'] as List;
    expect(unlinkedRows.any((row) => row['id'] == drawerId && row['device_id'] == ''), isTrue);
  });

  testWidgets(
    'AUD-T01C-M02-W2-SET-008-I-01 blank invoice prefix saves the documented default',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_documents')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('edit')));
      await tester.pumpAndSettle();

      final invoicePrefixField = find.byWidgetPredicate(
        (widget) => widget is TextField &&
            widget.decoration?.labelText == tr.text('invoice_prefix'),
      );
      expect(invoicePrefixField, findsOneWidget);
      await tester.enterText(invoicePrefixField, '   ');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      expect(store.runtime.profile.documentNumbering.invoicePrefix, 'INV-');
      final storedProfile = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final json = jsonDecode(storedProfile.read<String>('value'))
          as Map<String, dynamic>;
      expect(
        (json['documentNumbering'] as Map<String, dynamic>)['invoicePrefix'],
        'INV-',
      );
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-002-X-01 settings UI changes accounting cash policy',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await store.sync.ensureLoaded();
      await AccountingService.createCashLocation(
        name: 'Settings policy drawer',
        type: 'cash_drawer',
        code: 'W2-SET-002-CASH',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      final drawerId = (await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'W2-SET-002-CASH'",
      ).getSingle()).read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: drawerId,
        amount: 10,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      await expectLater(
        AccountingService.ensureCashOutflowAllowed(
          cashLocationId: drawerId,
          amount: 25,
        ),
        throwsStateError,
      );

      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final negativeCashSwitch = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      await tester.scrollUntilVisible(
        negativeCashSwitch,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(negativeCashSwitch, findsOneWidget);
      await tester.tap(negativeCashSwitch);
      await tester.pumpAndSettle();

      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);
      await AccountingService.ensureCashOutflowAllowed(
        cashLocationId: drawerId,
        amount: 25,
      );
      final settingChange = store.sync.changes.lastWhere(
        (change) => change.entityType == 'store_profile',
      );
      expect(settingChange.payload['allowNegativeCashBalance'], isTrue);
      final durablePolicyRow = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durablePolicy =
          jsonDecode(durablePolicyRow.read<String>('value'))
              as Map<String, dynamic>;
      expect(durablePolicy['allowNegativeCashBalance'], isTrue);
    },
  );

  testWidgets(
    'AUD-T01C-M02-W2-SET-015-R-01 cash policy survives SQLite and AppStore reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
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
            store: store,
            themeMode: ThemeMode.light,
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      final negativeCashSwitch = find.widgetWithText(
        SwitchListTile,
        tr.text('allow_negative_cash_balance'),
      );
      await tester.scrollUntilVisible(
        negativeCashSwitch,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(store.runtime.profile.allowNegativeCashBalance, isFalse);
      await tester.tap(negativeCashSwitch);
      await tester.pumpAndSettle();
      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await store.runtime.prepareForShutdown();
      store.dispose();
      await SqliteMigrationManager.shutdown();
      final reopenStatus =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(reopenStatus.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();

      final restarted = AppStore();
      await restarted.runtime.initialize();
      expect(restarted.runtime.profile.allowNegativeCashBalance, isTrue);
      expect(AccountingService.allowNegativeCashBalance, isTrue);
      final durableRow = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final durableProfile =
          jsonDecode(durableRow.read<String>('value')) as Map<String, dynamic>;
      expect(durableProfile['allowNegativeCashBalance'], isTrue);
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    },
  );
}
