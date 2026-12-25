import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/barcode_feedback_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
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

    test('device-name update normalizes, persists, and records the change', () async {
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
    });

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

    test('AUD-T01C-M02-W3-SET-018-CANDIDATE mid-write abort exposes partial settings', () async {
      const baseline = BarcodeFeedbackSettings(
        soundEnabled: true,
        vibrationEnabled: true,
        volume: 0.25,
      );
      await BarcodeFeedbackService.saveSettings(baseline);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w3_reject_barcode_vibration_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'barcode_feedback_vibration_enabled_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 barcode feedback settings failure');
        END
      ''');
      try {
        await expectLater(
          BarcodeFeedbackService.saveSettings(
            const BarcodeFeedbackSettings(
              soundEnabled: false,
              vibrationEnabled: false,
              volume: 0.73,
            ),
          ),
          throwsA(anything),
        );

        final persisted = await database.customSelect('''
          SELECT key, value FROM settings
          WHERE key IN (
            'barcode_feedback_sound_enabled_v1',
            'barcode_feedback_vibration_enabled_v1',
            'barcode_feedback_volume_v1'
          )
        ''').get();
        final values = <String, String>{
          for (final row in persisted)
            row.data['key'].toString(): row.data['value'].toString(),
        };
        expect(values['barcode_feedback_sound_enabled_v1'], 'false');
        expect(values['barcode_feedback_vibration_enabled_v1'], 'true');
        expect(values['barcode_feedback_volume_v1'], '0.25');
        final loaded = BarcodeFeedbackService.loadSettings();
        expect(loaded.soundEnabled, isFalse);
        expect(loaded.vibrationEnabled, isTrue);
        expect(loaded.volume, 0.25);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w3_reject_barcode_vibration_write',
        );
      }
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
