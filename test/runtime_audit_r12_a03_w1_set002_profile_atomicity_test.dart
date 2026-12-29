import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R12-A03-W1-SET-002-FA-01 AUD-T01C-R12-A03-W1-SET-003-FA-01 AUD-T01C-R12-A03-W1-SET-004-FA-01 AUD-T01C-R12-A03-W1-SET-005-FA-01 AUD-T01C-R12-A03-W1-SET-006-FA-01 AUD-T01C-R12-A03-W1-SET-007-FA-01 AUD-T01C-R12-A03-W1-SET-008-FA-01 AUD-T01C-R12-A03-W1-SET-012-FA-01 AUD-T01C-R12-A03-W1-SET-014-FA-01 AUD-T01C-R12-A03-W1-SET-015-FA-01 AUD-T01C-R12-A03-W1-SET-020-FA-01 AUD-T01C-R12-A03-W1-SET-022-FA-01 profile and outbox roll back together',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      await store.sync.ensureLoaded();
      const trigger = 'audit_r12_set002_fail_profile_outbox';
      const branch = OrganizationBranch(
        id: 'audit-r12-set003-branch',
        name: 'R12 Branch',
        code: 'R12-B',
      );
      final before = store.runtime.profile;
      final proposedExchangeRates = <CurrencyExchangeRate>[
        ...before.exchangeRates,
        CurrencyExchangeRate(
          id: 'audit-r12-set007-rate',
          fromCurrency: 'USD',
          toCurrency: 'LBP',
          rate: 92000,
          effectiveAt: DateTime.utc(2026, 1, 1),
        ),
      ];
      final proposedCurrencies = before.currencies
          .map((item) => item.copyWith(
                isBase: item.code == 'LBP',
                isActive: item.code == 'USD' ? !item.isActive : item.isActive,
              ))
          .toList(growable: true);
      if (!proposedCurrencies.any((item) => item.code == 'LBP')) {
        proposedCurrencies.add(const FinancialCurrency(
          code: 'LBP',
          name: 'Lebanese Pound',
          symbol: 'LBP',
          decimalPlaces: 0,
          cashDecimalPlaces: 0,
          isBase: true,
        ));
      }
      final beforeRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      final beforeEvents = store.sync.changes
          .where((change) => change.entityType == 'store_profile')
          .length;
      await db.customStatement('''
        CREATE TRIGGER $trigger BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'store_profile'
        BEGIN SELECT RAISE(ABORT, 'injected profile outbox failure'); END;
      ''');

      final proposed = before.copyWith(
            name: 'Uncommitted R12 profile',
            legalName: 'Uncommitted R12 Legal Details',
            logoDataBase64: 'dW5jb21taXR0ZWQtbG9nbw==',
            logoFileName: 'uncommitted-r12.png',
            logoMimeType: 'image/png',
            currency: 'LBP',
            baseCurrency: 'LBP',
            currencies: proposedCurrencies,
            exchangeRates: proposedExchangeRates,
            defaultProductCurrency: 'LBP',
            defaultSaleInvoiceCurrency: 'LBP',
            defaultSalePaymentCurrency: 'LBP',
            documentNumbering: const DocumentNumberingSettings(
              invoicePrefix: 'R12-UNCOMMITTED-',
            ),
            printSettings: const PrintSettings(
              printers: <PrintPrinterProfile>[
                PrintPrinterProfile(
                  id: 'audit-r12-print',
                  name: 'R12 Printer',
                  url: 'usb://r12',
                ),
              ],
              documents: <String, PrintDocumentSettings>{
                PrintDocumentKeys.salesInvoice: PrintDocumentSettings(
                  format: PrintPaperFormats.mm80,
                  printerId: 'audit-r12-print',
                  directPrint: true,
                  copies: 2,
                ),
              },
            ),
            allowNegativeStock: !before.allowNegativeStock,
            allowNegativeCashBalance: !before.allowNegativeCashBalance,
            branches: <OrganizationBranch>[branch],
          );
      Future<List<Map<String, Object?>>> snapshot(String table) async =>
          (await db.customSelect('SELECT * FROM $table').get())
              .map((row) => row.data)
              .toList();
      final beforeSettings = await snapshot('settings');
      final beforeDurableEvents = await snapshot('sync_events');
      final beforePending = await snapshot('pending_sync_changes');
      final beforeQueue = await snapshot('sync_queue');
      try {
        await expectLater(
          store.runtime.updateStoreProfile(proposed, requestId: 'r14-profile-intent'),
          throwsA(predicate<Object>(
            (error) => error.toString().contains('injected profile outbox failure'),
          )),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final afterRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).data['value'];
      expect(afterRaw, beforeRaw);
      expect(LocalDatabaseService.getString('store_profile_v5'), beforeRaw);
      expect(store.runtime.profile.name, before.name);
      expect(store.runtime.profile.legalName, before.legalName);
      expect(store.runtime.profile.logoDataBase64, before.logoDataBase64);
      expect(store.runtime.profile.logoFileName, before.logoFileName);
      expect(store.runtime.profile.logoMimeType, before.logoMimeType);
      expect(store.runtime.profile.currency, before.currency);
      expect(store.runtime.profile.baseCurrency, before.baseCurrency);
      expect(store.runtime.profile.currencies, before.currencies);
      expect(store.runtime.profile.exchangeRates, before.exchangeRates);
      expect(store.runtime.profile.defaultProductCurrency,
          before.defaultProductCurrency);
      expect(store.runtime.profile.defaultSaleInvoiceCurrency,
          before.defaultSaleInvoiceCurrency);
      expect(store.runtime.profile.defaultSalePaymentCurrency,
          before.defaultSalePaymentCurrency);
      expect(store.runtime.profile.documentNumbering, before.documentNumbering);
      expect(store.runtime.profile.printSettings.toJson(),
          before.printSettings.toJson());
      expect(store.runtime.profile.allowNegativeStock,
          before.allowNegativeStock);
      expect(store.runtime.profile.allowNegativeCashBalance,
          before.allowNegativeCashBalance);
      expect(store.runtime.profile.branches, before.branches);
      expect(AccountingService.allowNegativeCashBalance,
          before.allowNegativeCashBalance);
      expect(
        store.sync.changes
            .where((change) => change.entityType == 'store_profile')
            .length,
        beforeEvents,
      );
      expect(await snapshot('settings'), beforeSettings);
      expect(await snapshot('sync_events'), beforeDurableEvents);
      expect(await snapshot('pending_sync_changes'), beforePending);
      expect(await snapshot('sync_queue'), beforeQueue);

      // Prove the failure was recoverable and not an earlier validation error.
      await store.runtime.updateStoreProfile(proposed, requestId: 'r14-profile-intent');
      final savedRaw = (await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).read<String>('value');
      expect(jsonDecode(savedRaw), store.runtime.profile.toJson());
      expect(LocalDatabaseService.getString('store_profile_v5'), savedRaw);
      expect(store.runtime.profile.name, proposed.name);
      expect(store.runtime.profile.legalName, proposed.legalName);
      expect(store.runtime.profile.documentNumbering.invoicePrefix,
          proposed.documentNumbering.invoicePrefix);
      expect(store.runtime.profile.allowNegativeCashBalance,
          proposed.allowNegativeCashBalance);
      expect(AccountingService.allowNegativeCashBalance,
          proposed.allowNegativeCashBalance);
      final afterEvents = store.sync.changes
          .where((change) => change.entityType == 'store_profile')
          .toList();
      expect(afterEvents, hasLength(beforeEvents + 1));
      expect(afterEvents.last.payload['name'], proposed.name);
      expect((await snapshot('sync_events')).length,
          beforeDurableEvents.length + 1);
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.profile.toJson(), jsonDecode(savedRaw));
      final committedEvents = await snapshot('sync_events');
      final committedPending = await snapshot('pending_sync_changes');
      final committedQueue = await snapshot('sync_queue');
      await store.runtime.updateStoreProfile(proposed, requestId: 'r14-profile-intent');
      await store.runtime.updateStoreProfile(proposed, requestId: 'r14-identical-edit');
      expect(await snapshot('sync_events'), committedEvents);
      expect(await snapshot('pending_sync_changes'), committedPending);
      expect(await snapshot('sync_queue'), committedQueue);
      expect((await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle()).read<String>('value'), savedRaw);
      expect(store.runtime.profile.toJson(), jsonDecode(savedRaw));
      expect(await snapshot('sync_events'), hasLength(beforeDurableEvents.length + 1));
      expect(await snapshot('settings'), contains(predicate<Map<String, Object?>>(
        (row) => row['key'].toString().startsWith('store_profile_receipt_v1_'),
      )));
      await expectLater(
        store.runtime.updateStoreProfile(proposed.copyWith(name: 'conflicting reuse'),
            requestId: 'r14-profile-intent'),
        throwsStateError,
      );
      final distinct = store.runtime.profile.copyWith(name: 'R14 distinct profile edit');
      await store.runtime.updateStoreProfile(distinct, requestId: 'r14-distinct-edit');
      await store.runtime.updateStoreProfile(proposed, requestId: 'r14-profile-intent');
      expect(store.runtime.profile.name, distinct.name);
      expect(await snapshot('sync_events'), hasLength(beforeDurableEvents.length + 2));
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.runtime.profile.name, distinct.name);
      final existing = store.runtime.profile.branches.single;
      final second = OrganizationBranch(
        id: 'r14-distinct-branch',
        name: existing.name,
        code: existing.code,
      );
      final twoBranches = store.runtime.profile.copyWith(
        branches: [...store.runtime.profile.branches, second],
      );
      await store.runtime.updateStoreProfile(twoBranches, requestId: 'r14-new-branch');
      await store.runtime.updateStoreProfile(twoBranches, requestId: 'r14-new-branch');
      expect(store.runtime.profile.branches.map((item) => item.id),
          [existing.id, second.id]);
      expect(await snapshot('sync_events'), hasLength(beforeDurableEvents.length + 3));
    },
  );
}
