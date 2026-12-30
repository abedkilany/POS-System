import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_balance_policy_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/features/settings/organization_logo_input_validation.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart';

class _ProfileWriteGateDatabase extends VentioDriftDatabase {
  _ProfileWriteGateDatabase() : super(NativeDatabase.memory());

  final staged = Completer<void>();
  final release = Completer<void>();
  bool holdNextTransaction = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) {
    if (!holdNextTransaction) {
      return super.transaction(action, requireNew: requireNew);
    }
    holdNextTransaction = false;
    return super.transaction(() async {
      final result = await action();
      staged.complete();
      await release.future;
      return result;
    }, requireNew: requireNew);
  }
}

class _LogoPicker extends FilePicker {
  Uint8List? bytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(name: 'fixture-candidate.png', size: bytes!.length, bytes: bytes),
      ]);
}

Widget _settingsHost(AppStore store) => m03App(Scaffold(
      body: SettingsPage(
        store: store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      ),
    ));

Finder _inside(Finder root, Finder child) =>
    find.descendant(of: root, matching: child);

Future<void> _editCard(
  WidgetTester tester, Finder scope, String title,
) async {
  final cardTitle = _inside(scope, find.text(title));
  if (cardTitle.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      cardTitle, 280,
      scrollable: _inside(scope, find.byType(Scrollable)).last,
    );
  }
  final card = find.ancestor(of: cardTitle.first, matching: find.byType(Card)).first;
  final settings = _inside(scope, find.byType(SettingsPage));
  final tr = AppLocalizations.of(tester.element(settings));
  await tester.tap(_inside(card, find.widgetWithText(FilledButton, tr.text('edit'))));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _openSettingsSection(
  WidgetTester tester, Finder scope, String key,
) async {
  final settings = _inside(scope, find.byType(SettingsPage));
  final tr = AppLocalizations.of(tester.element(settings));
  final menu = _inside(scope, find.text(tr.text(key))).first;
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _fillProfileEditor(
  WidgetTester tester, Finder scope, List<String> values,
) async {
  final fields = _inside(_inside(scope, find.byType(AlertDialog)), find.byType(TextField));
  expect(fields, hasLength(values.length));
  for (var i = 0; i < values.length; i++) {
    await tester.ensureVisible(fields.at(i));
    await tester.enterText(fields.at(i), values[i]);
  }
}


Future<({M03Fixture fixture, _ProfileWriteGateDatabase database,
    Finder first, Finder second})> _mountOverlappingEditors(
  WidgetTester tester, {
  Future<void> Function(M03Fixture)? prepare,
}) async {
  tester.view.physicalSize = const Size(2240, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final database = _ProfileWriteGateDatabase();
  final fixture = (await tester.runAsync(
    () => M03Fixture.open(databaseOverride: database),
  ))!;
  addTearDown(() {
    if (!database.release.isCompleted) database.release.complete();
  });
  if (prepare != null) await tester.runAsync(() => prepare(fixture));
  await tester.pumpWidget(Directionality(
    textDirection: TextDirection.ltr,
    child: Row(children: [
      for (final label in ['first-settings', 'second-settings'])
        Expanded(child: KeyedSubtree(
          key: ValueKey(label),
          child: _settingsHost(fixture.store),
        )),
    ]),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  return (
    fixture: fixture,
    database: database,
    first: find.byKey(const ValueKey('first-settings')),
    second: find.byKey(const ValueKey('second-settings')),
  );
}

Future<void> _overlapWrites(
  WidgetTester tester,
  _ProfileWriteGateDatabase database,
  Future<void> Function() first,
  Future<void> Function() second,
  VoidCallback assertPrior,
) async {
  database.holdNextTransaction = true;
  await first();
  for (var i = 0; i < 50 && !database.staged.isCompleted; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(database.staged.isCompleted, isTrue);
  assertPrior();
  await second();
  await tester.pump(const Duration(milliseconds: 350));
  assertPrior();
  database.release.complete();
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Finder _settingsSave(Finder scope) =>
    _inside(_inside(scope, find.byType(AlertDialog)),
        find.widgetWithText(FilledButton, 'Save'));

Future<StoreProfile> _durableProfile() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).get();
  expect(rows, hasLength(1));
  return StoreProfile.fromJson(
    jsonDecode(rows.single.read<String>('value')) as Map<String, dynamic>,
  );
}

Future<void> _raceProfiles(
  dynamic store,
  StoreProfile first,
  StoreProfile second,
  String prefix,
) async {
  await Future.wait<void>([
    store.runtime.updateStoreProfile(first, requestId: '$prefix-a'),
    store.runtime.updateStoreProfile(second, requestId: '$prefix-b'),
  ]);
  await store.runtime.reloadAllAfterDatabaseChange();
  final saved = store.runtime.profile.toJson();
  expect(saved, anyOf(equals(first.toJson()), equals(second.toJson())));
  expect((await _durableProfile()).toJson(), saved);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'SET-004 two mounted organization editors serialize complete legal snapshots',
    (tester) async {
      tester.view.physicalSize = const Size(2240, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final database = _ProfileWriteGateDatabase();
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(databaseOverride: database),
      ))!;
      addTearDown(() {
        if (!database.release.isCompleted) database.release.complete();
      });
      final profileBefore = fixture.store.runtime.profile;
      final editors = [
        for (final suffix in ['A', 'B'])
          KeyedSubtree(key: ValueKey(suffix), child: _settingsHost(fixture.store)),
      ];
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Row(children: [for (final editor in editors) Expanded(child: editor)]),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final first = find.byKey(const ValueKey('A'));
      final second = find.byKey(const ValueKey('B'));
      for (final scope in [first, second]) {
        await _openSettingsSection(tester, scope, 'settings_general');
        final tr = AppLocalizations.of(tester.element(_inside(scope, find.byType(SettingsPage))));
        await _editCard(tester, scope, tr.text('organization_legal'));
      }
      const a = ['Company legal A', 'VAT-A', 'TAX-A', 'REG-A', 'Country A',
        'Region A', 'City A', 'Address A'];
      const b = ['Company legal B', 'VAT-B', 'TAX-B', 'REG-B', 'Country B',
        'Region B', 'City B', 'Address B'];
      await _fillProfileEditor(tester, first, a);
      await _fillProfileEditor(tester, second, b);

      Finder save(Finder scope) => _inside(
        _inside(scope, find.byType(AlertDialog)),
        find.widgetWithText(FilledButton, 'Save'),
      );
      database.holdNextTransaction = true;
      await tester.tap(save(first));
      for (var i = 0; i < 50 && !database.staged.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(database.staged.isCompleted, isTrue);
      expect(fixture.store.runtime.profile.legalName, profileBefore.legalName);
      await tester.tap(save(second));
      await tester.pump(const Duration(milliseconds: 350));
      expect(fixture.store.runtime.profile.legalName, profileBefore.legalName);
      database.release.complete();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final expected = profileBefore.copyWith(
        legalName: b[0], vatNumber: b[1], taxRegistrationNumber: b[2],
        commercialRegisterNumber: b[3], country: b[4], governorate: b[5],
        city: b[6], address: b[7],
      ).toJson();
      expect((await _durableProfile()).toJson(), expected);
      expect(fixture.store.runtime.profile.toJson(), expected);
      final rows = await database.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'store_profile' AND entity_id = 'store'",
      ).get();
      expect(rows, hasLength(2));
    },
  );

  testWidgets(
    'SET-005 mounted branding rejects corrupt and oversized input without replacing the stored logo',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      const originalBytes =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC';
      final original = fixture.store.runtime.profile.copyWith(
        logoDataBase64: originalBytes,
        logoFileName: 'original-audit-logo.png',
        logoMimeType: 'image/png',
      );
      await tester.runAsync(() => fixture.store.runtime.updateStoreProfile(original));
      final before = (await _durableProfile()).toJson();
      final previous = FilePicker.platform;
      final picker = _LogoPicker();
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);

      const host = ValueKey('branding-host');
      await tester.pumpWidget(KeyedSubtree(key: host, child: _settingsHost(fixture.store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final scope = find.byKey(host);
      await _openSettingsSection(tester, scope, 'settings_general');
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await _editCard(tester, scope, tr.text('organization_branding'));
      final dialog = find.byType(AlertDialog);
      final pick = _inside(dialog, find.widgetWithText(OutlinedButton, 'Choose logo'));
      expect(_inside(dialog, find.text('original-audit-logo.png')), findsOneWidget);
      for (final (bytes, message) in [
        (Uint8List.fromList([1, 2, 3]), tr.text('save_failed')),
        (Uint8List(2 * 1024 * 1024 + 1), tr.text('logo_too_large')),
      ]) {
        picker.bytes = bytes;
        await tester.ensureVisible(pick);
        await tester.tap(pick);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        expect(find.text(message), findsOneWidget);
        expect(_inside(dialog, find.text('original-audit-logo.png')), findsOneWidget);
        expect((await _durableProfile()).toJson(), before);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }
    },
  );

  testWidgets(
    'SET-008 mounted numbering preferences are consumed by the next persisted invoice',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await m03OpenWidgetFixture(tester);
      final store = fixture.store;
      await tester.runAsync(() => store.catalog.addOrUpdateProduct(
        support.phase5Product(id: 'r18-set008-item', code: 'SET008', stock: 5),
      ));
      const host = ValueKey('document-settings-host');
      await tester.pumpWidget(KeyedSubtree(key: host, child: _settingsHost(store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final scope = find.byKey(host);
      await _openSettingsSection(tester, scope, 'settings_documents');
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await _editCard(tester, scope, tr.text('document_settings'));
      await _fillProfileEditor(tester, scope, [
        'AUDIT-SALE-', 'AUDIT-QUOTE-', 'AUDIT-PURCHASE-', 'AUDIT-DELIVERY-', 'AUDIT-RETURN-',
      ]);
      await tester.tap(_inside(find.byType(AlertDialog), find.widgetWithText(FilledButton, tr.text('save'))));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect((await _durableProfile()).documentNumbering.invoicePrefix, 'AUDIT-SALE-');
      final issued = (await tester.runAsync(() => store.commerce.createSale(
        customerName: 'Numbering fixture',
        paymentMethod: 'Cash',
        paymentStatus: 'paid',
        items: const [
          SaleItem(productId: 'r18-set008-item', productName: 'Numbering product',
            quantity: 1, unitPrice: 12),
        ],
      )))!;
      expect(issued.invoiceNo, startsWith('AUDIT-SALE-'));
      final row = await fixture.database.customSelect(
        'SELECT invoice_no FROM sales WHERE id = ?',
        variables: [Variable<String>(issued.id)],
      ).getSingle();
      expect(row.read<String>('invoice_no'), issued.invoiceNo);
    },
  );

  testWidgets(
    'SET-008 overlapping mounted numbering saves converge on a complete later snapshot',
    (tester) async {
      final editors = await _mountOverlappingEditors(tester);
      final original = editors.fixture.store.runtime.profile.documentNumbering.toJson();
      const firstPrefixes = ['A-INV-', 'A-QUO-', 'A-PO-', 'A-DN-', 'A-RET-'];
      const secondPrefixes = ['B-INV-', 'B-QUO-', 'B-PO-', 'B-DN-', 'B-RET-'];
      for (final scope in [editors.first, editors.second]) {
        await _openSettingsSection(tester, scope, 'settings_documents');
        final settings = _inside(scope, find.byType(SettingsPage));
        final tr = AppLocalizations.of(tester.element(settings));
        await _editCard(tester, scope, tr.text('document_settings'));
      }
      await _fillProfileEditor(tester, editors.first, firstPrefixes);
      await _fillProfileEditor(tester, editors.second, secondPrefixes);
      await _overlapWrites(
        tester, editors.database,
        () => tester.tap(_settingsSave(editors.first)),
        () => tester.tap(_settingsSave(editors.second)),
        () => expect(editors.fixture.store.runtime.profile.documentNumbering.toJson(), original),
      );
      final persisted = (await _durableProfile()).documentNumbering;
      expect(persisted.invoicePrefix, secondPrefixes[0]);
      expect(persisted.quotePrefix, secondPrefixes[1]);
      expect(persisted.purchasePrefix, secondPrefixes[2]);
      expect(persisted.deliveryNotePrefix, secondPrefixes[3]);
      expect(persisted.returnPrefix, secondPrefixes[4]);
      expect(editors.fixture.store.runtime.profile.documentNumbering.toJson(), persisted.toJson());
    },
  );

  testWidgets(
    'SET-015 overlapping mounted cash policy saves update the authoritative cash guard',
    (tester) async {
      final editors = await _mountOverlappingEditors(tester);
      final initial = editors.fixture.store.runtime.profile.allowNegativeCashBalance;
      final switches = <SwitchListTile>[];
      for (final scope in [editors.first, editors.second]) {
        await _openSettingsSection(tester, scope, 'settings_general');
        final settings = _inside(scope, find.byType(SettingsPage));
        final tr = AppLocalizations.of(tester.element(settings));
        final field = _inside(scope, find.widgetWithText(
          SwitchListTile, tr.text('allow_negative_cash_balance'),
        ));
        if (field.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            field, 300, scrollable: _inside(scope, find.byType(Scrollable)).last,
          );
        }
        switches.add(tester.widget<SwitchListTile>(field));
      }
      final firstValue = !initial;
      await _overlapWrites(
        tester, editors.database,
        () async => switches.first.onChanged!(firstValue),
        () async => switches.last.onChanged!(initial),
        () => expect(CashBalancePolicyService.allowNegativeCashBalance, initial),
      );
      final durable = await _durableProfile();
      expect(durable.allowNegativeCashBalance, initial);
      expect(editors.fixture.store.runtime.profile.toJson(), durable.toJson());
      expect(CashBalancePolicyService.allowNegativeCashBalance, initial);
      final events = await editors.database.customSelect(
        "SELECT payload_json FROM sync_events WHERE entity_type = 'store_profile' ORDER BY sequence",
      ).get();
      final policies = events.map((row) =>
        (jsonDecode(row.read<String>('payload_json')) as Map)['allowNegativeCashBalance']);
      expect(policies.toList().reversed.take(2), [initial, firstValue]);
    },
  );

  testWidgets(
    'SET-007 overlapping mounted edits of one rate persist the later exact conversion',
    (tester) async {
      final at = DateTime(2026, 1, 1);
      final original = CurrencyExchangeRate(
        id: 'mounted-rate-concurrency', fromCurrency: 'USD', toCurrency: 'LBP',
        rate: 90000, effectiveAt: at, source: 'manual', note: 'Initial fixture',
      );
      final editors = await _mountOverlappingEditors(
        tester,
        prepare: (fixture) => fixture.store.runtime.updateStoreProfile(
          fixture.store.runtime.profile.copyWith(
            exchangeRates: [original],
            usdToLbpRate: 90000,
          ),
        ),
      );
      for (final scope in [editors.first, editors.second]) {
        await _openSettingsSection(tester, scope, 'settings_currency_pricing');
        final tileName = _inside(scope, find.text('1 USD = 90000 LBP'));
        if (tileName.evaluate().isEmpty) {
          await tester.scrollUntilVisible(tileName, 360,
            scrollable: _inside(scope, find.byType(Scrollable)).last);
        }
        final tile = find.ancestor(of: tileName, matching: find.byType(ListTile)).first;
        final icon = _inside(tile, find.byType(IconButton));
        await tester.ensureVisible(icon);
        await tester.tap(icon);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      }

      for (final (scope, value, note) in [
        (editors.first, '91000', 'First update'),
        (editors.second, '92000', 'Second update'),
      ]) {
        final fields = _inside(_inside(scope, find.byType(AlertDialog)), find.byType(TextFormField));
        await tester.enterText(fields.at(0), value);
        await tester.enterText(fields.at(1), note);
      }

      await _overlapWrites(
        tester, editors.database,
        () => tester.tap(_settingsSave(editors.first)),
        () => tester.tap(_settingsSave(editors.second)),
        () => expect(editors.fixture.store.runtime.profile.exchangeRates.single.rate, 90000),
      );
      final durable = await _durableProfile();
      expect(durable.exchangeRates, hasLength(1));
      expect(durable.exchangeRates.single.id, original.id);
      expect(durable.exchangeRates.single.rate, 92000);
      expect(durable.exchangeRates.single.note, 'Second update');
      expect(durable.usdToLbpRate, 92000);
      expect(editors.fixture.store.runtime.profile.exchangeRateForDate(
        'USD', 'LBP', effectiveAt: DateTime.now(),
      )?.rate, 92000);
    },
  );

  test(
    'SET-012 and SET-015 synchronize company profile and cash policy while preserving each local printer',
    () async {
      const hostPrinter = PrintSettings(
        printers: [
          PrintPrinterProfile(id: 'host-fixture-printer', name: 'Host printer', url: 'test://host'),
        ],
        documents: {
          PrintDocumentKeys.cashReceipt: PrintDocumentSettings(
            format: PrintPaperFormats.mm58, printerId: 'host-fixture-printer',
            directPrint: true, copies: 3,
          ),
        },
      );
      const clientPrinter = PrintSettings(
        showOptionsBeforePrint: true,
        printSalesInvoiceAfterSave: false,
        printers: [
          PrintPrinterProfile(id: 'client-fixture-printer', name: 'Client printer', url: 'test://client'),
        ],
        documents: {
          PrintDocumentKeys.cashReceipt: PrintDocumentSettings(
            format: PrintPaperFormats.a4, printerId: 'client-fixture-printer',
            copies: 2,
          ),
        },
      );

      final host = await M03Fixture.open(role: DeviceRole.host);
      final hostId = host.store.runtime.identity.deviceId;
      await host.store.runtime.updateStoreProfile(
        host.store.runtime.profile.copyWith(footerNote: 'Audit initial company profile'),
      );
      final originalEvents = host.store.sync.changes
          .where((change) => change.entityType == 'store_profile').length;
      final originalProfile = host.store.runtime.profile;
      await host.store.runtime.updateStoreProfile(
        originalProfile.copyWith(printSettings: hostPrinter),
      );
      expect((await _durableProfile()).printSettings.toJson(), hostPrinter.toJson());
      expect(host.store.sync.changes
          .where((change) => change.entityType == 'store_profile').length, originalEvents);
      await host.store.runtime.updateStoreProfile(
        host.store.runtime.profile.copyWith(
          legalName: 'Audit company snapshot', footerNote: 'Company footer',
          allowNegativeCashBalance: true,
        ),
      );
      final chunks = await host.store.sync.exportSnapshotChunks(kind: 'full_store');
      final snapshot = host.store.sync.snapshotPayloadFromChunks(chunks);
      expect(snapshot['storeProfile'], isNot(contains('printSettings')));
      expect(snapshot['storeProfile'], containsPair('allowNegativeCashBalance', true));
      await host.store.runtime.updateStoreProfile(
        host.store.runtime.profile.copyWith(
          legalName: 'Audit company delta', allowNegativeCashBalance: false,
        ),
      );
      final delta = host.store.sync.changes.lastWhere(
        (change) => change.entityType == 'store_profile',
      );
      expect(delta.payload, isNot(contains('printSettings')));
      final legacyEvent = delta.copyWith(payload: {
        ...delta.payload,
        'printSettings': hostPrinter.toJson(),
      });
      expect(legacyEvent.toJson()['payload'], isNot(contains('printSettings')));
      await host.close();

      final client = await M03Fixture.open(
        role: DeviceRole.client,
        pairedHostDeviceId: hostId,
      );
      await client.store.runtime.updateStoreProfile(
        client.store.runtime.profile.copyWith(printSettings: clientPrinter),
      );
      expect((await _durableProfile()).printSettings.toJson(), clientPrinter.toJson());
      await client.store.sync.importSnapshotJson(jsonEncode({'snapshotChunks': chunks}));
      var received = await _durableProfile();
      expect(received.legalName, 'Audit company snapshot');
      expect(received.footerNote, 'Company footer');
      expect(received.printSettings.toJson(), clientPrinter.toJson());
      expect(received.allowNegativeCashBalance, isTrue);

      await AccountingService.createCashLocation(
        name: 'Profile sync empty fixture drawer',
        type: 'cash_drawer',
        code: 'R18-PROFILE-SYNC',
      );
      final location = await client.database.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'R18-PROFILE-SYNC'",
      ).getSingle();
      Future<void> outflow() => CashBalancePolicyService.ensureOutflowAllowed(
        cashLocationId: location.read<String>('id'),
        amount: 25,
        database: client.database,
      );
      await outflow();
      await expectLater(
        client.store.sync.applyRemoteChanges(
          [legacyEvent.copyWith(storeId: 'FOREIGN-R18-PROFILE')],
          markAppliedAsSynced: true,
        ),
        throwsStateError,
      );
      expect((await _durableProfile()).allowNegativeCashBalance, isTrue);
      await client.store.sync.applyRemoteChanges(
        [legacyEvent],
        markAppliedAsSynced: true,
      );
      received = await _durableProfile();
      expect(received.legalName, 'Audit company delta');
      expect(received.footerNote, 'Company footer');
      expect(received.printSettings.toJson(), clientPrinter.toJson());
      expect(client.store.runtime.profile.printSettings.toJson(), clientPrinter.toJson());
      expect(received.allowNegativeCashBalance, isFalse);
      await expectLater(outflow(), throwsA(
        predicate<Object>((error) => error.toString().contains('Insufficient cash balance')),
      ));
    },
  );

  test('SET-004 legal details persist one complete winning snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(
      legalName: 'Company legal A', vatNumber: 'VAT-A',
      taxRegistrationNumber: 'TAX-A', commercialRegisterNumber: 'REG-A',
      country: 'Country A', governorate: 'Governorate A', city: 'City A',
      address: 'Address A',
    );
    final second = initial.copyWith(
      legalName: 'Company legal B', vatNumber: 'VAT-B',
      taxRegistrationNumber: 'TAX-B', commercialRegisterNumber: 'REG-B',
      country: 'Country B', governorate: 'Governorate B', city: 'City B',
      address: 'Address B',
    );
    await _raceProfiles(store, first, second, 'r18-a01-set004');
  });

  test('SET-005 rejects corrupt and oversized logo bytes before accepting input', () async {
    const maxBytes = 2 * 1024 * 1024;
    expect(
      await validateOrganizationLogoImage(Uint8List.fromList([1, 2, 3]), maxBytes: maxBytes),
      OrganizationLogoInputValidation.invalidImage,
    );
    expect(
      await validateOrganizationLogoImage(Uint8List(maxBytes + 1), maxBytes: maxBytes),
      OrganizationLogoInputValidation.tooLarge,
    );
    // A valid one-pixel PNG exercises the platform image decoder.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
    );
    expect(
      await validateOrganizationLogoImage(Uint8List.fromList(png), maxBytes: maxBytes),
      OrganizationLogoInputValidation.accepted,
    );
  });

  test('SET-007 exchange rate durable readback matches the conversion consumer', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final at = DateTime.utc(2026, 3, 1);
    final rateA = CurrencyExchangeRate(
      id: 'r18-set007', fromCurrency: 'USD', toCurrency: 'LBP', rate: 90000,
      effectiveAt: at, source: 'manual', note: 'A',
    );
    final rateB = rateA.copyWith(rate: 91000, note: 'B');
    StoreProfile withRate(CurrencyExchangeRate rate) => initial.copyWith(
      exchangeRates: [...initial.exchangeRates.where((e) => e.id != rate.id), rate],
      usdToLbpRate: rate.rate,
    );
    final first = withRate(rateA);
    final second = withRate(rateB);
    await _raceProfiles(store, first, second, 'r18-a01-set007');
    final savedRate = store.runtime.profile.exchangeRateForDate(
      'USD', 'LBP', effectiveAt: at,
    );
    expect(savedRate?.rate, store.runtime.profile.usdToLbpRate);
    expect(savedRate?.note, anyOf('A', 'B'));
  });

  test('SET-008 competing numbering edits persist one coherent configuration', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(documentNumbering: const DocumentNumberingSettings(
      invoicePrefix: 'R18-A-', quotePrefix: 'R18-A-Q-',
      purchasePrefix: 'R18-A-P-', deliveryNotePrefix: 'R18-A-D-', returnPrefix: 'R18-A-R-',
    ));
    final second = initial.copyWith(documentNumbering: const DocumentNumberingSettings(
      invoicePrefix: 'R18-B-', quotePrefix: 'R18-B-Q-',
      purchasePrefix: 'R18-B-P-', deliveryNotePrefix: 'R18-B-D-', returnPrefix: 'R18-B-R-',
    ));
    await _raceProfiles(store, first, second, 'r18-a01-set008');
    final saved = store.runtime.profile.documentNumbering;
    expect(saved.invoicePrefix, anyOf('R18-A-', 'R18-B-'));
    final prefix = saved.invoicePrefix.startsWith('R18-A-') ? 'R18-A-' : 'R18-B-';
    expect(saved.quotePrefix, '${prefix}Q-');
    expect(saved.purchasePrefix, '${prefix}P-');
    expect(saved.deliveryNotePrefix, '${prefix}D-');
    expect(saved.returnPrefix, '${prefix}R-');
  });

  test('SET-015 winning negative-cash policy is the cash consumer policy', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final first = initial.copyWith(allowNegativeCashBalance: true);
    final second = initial.copyWith(allowNegativeCashBalance: false);
    await _raceProfiles(store, first, second, 'r18-a01-set015');
    expect(CashBalancePolicyService.allowNegativeCashBalance,
        store.runtime.profile.allowNegativeCashBalance);
  });

  testWidgets(
    'SET-022 mounted financial defaults overlap currency disabling and persist one valid snapshot',
    (tester) async {
      final editors = await _mountOverlappingEditors(tester, prepare: (fixture) async {
        final profile = fixture.store.runtime.profile;
        await fixture.store.runtime.updateStoreProfile(profile.copyWith(
          baseCurrency: 'USD',
          currency: 'USD',
          currencies: [
            for (final currency in profile.currencies)
              currency.copyWith(
                isBase: currency.code == 'USD',
                isActive: ['USD', 'LBP'].contains(currency.code),
              ),
          ],
          defaultProductCurrency: 'LBP',
          defaultSaleInvoiceCurrency: 'LBP',
          defaultSalePaymentCurrency: 'LBP',
          priceDisplayMode: 'multiple',
          priceDisplayCurrencies: ['LBP'],
          priceStorageDecimals: 4,
        ));
      });
      final original = editors.fixture.store.runtime.profile;
      for (final scope in [editors.first, editors.second]) {
        await _openSettingsSection(tester, scope, 'settings_currency_pricing');
      }
      final tr = AppLocalizations.of(tester.element(
        _inside(editors.first, find.byType(SettingsPage)),
      ));
      await _editCard(tester, editors.first, tr.text('currencies_pricing'));
      final financialDialog = _inside(editors.first, find.byType(AlertDialog));
      final storageField = tester.widget<DropdownButtonFormField<int>>(
        _inside(financialDialog, find.byType(DropdownButtonFormField<int>)),
      );
      final productField = tester.widget<DropdownButtonFormField<String>>(
        _inside(financialDialog, find.byWidgetPredicate(
          (widget) => widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('default_product_currency'),
        )),
      );
      productField.onChanged!('USD');
      storageField.onChanged!(6);
      await tester.pump();

      final currency = original.currencyByCode('LBP');
      final target = _inside(editors.second, find.text('LBP · ${currency.name}'));
      if (target.evaluate().isEmpty) {
        await tester.scrollUntilVisible(target, 320,
          scrollable: _inside(editors.second, find.byType(Scrollable)).last);
      }
      final row = find.ancestor(of: target, matching: find.byType(ListTile)).first;
      final edit = _inside(row, find.byType(IconButton));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final currencyDialog = _inside(editors.second, find.byType(AlertDialog));
      final active = _inside(currencyDialog,
        find.widgetWithText(SwitchListTile, tr.text('active')));
      tester.widget<SwitchListTile>(active).onChanged!(false);
      await tester.pump();

      await _overlapWrites(tester, editors.database,
        () => tester.tap(_settingsSave(editors.first)),
        () => tester.tap(_settingsSave(editors.second)),
        () => expect(editors.fixture.store.runtime.profile.toJson(), original.toJson()),
      );
      final rowAfter = await editors.database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final raw = jsonDecode(rowAfter.read<String>('value')) as Map<String, dynamic>;
      final currencies = (raw['currencies'] as List).cast<Map<String, dynamic>>();
      expect(currencies.where((row) => row['isActive'] == true)
        .map((row) => row['code']), ['USD']);
      expect(currencies.where((row) => row['isBase'] == true)
        .map((row) => row['code']), ['USD']);
      for (final key in ['currency', 'baseCurrency', 'defaultProductCurrency',
        'defaultSaleInvoiceCurrency', 'defaultSalePaymentCurrency']) {
        expect(raw[key], 'USD', reason: key);
      }
      expect(raw['priceStorageDecimals'], 4);
      expect(raw['priceDisplayMode'], 'multiple');
      expect(raw['priceDisplayCurrencies'], ['USD']);
      expect(editors.fixture.store.runtime.profile.toJson(), raw);
      final events = await editors.database.customSelect(
        "SELECT payload_json FROM sync_events WHERE entity_type = 'store_profile' "
        "ORDER BY sequence DESC LIMIT 2",
      ).get();
      final profiles = events.map((event) => jsonDecode(
        event.read<String>('payload_json'),
      ) as Map).toList();
      expect(profiles.map((event) => event['priceStorageDecimals']), [4, 6]);
      expect(profiles.map((event) => event['defaultProductCurrency']), ['USD', 'USD']);
      expect(profiles.map((event) => event['defaultSaleInvoiceCurrency']), ['USD', 'LBP']);
    },
  );

  test('SET-022 financial defaults and currencies remain one valid snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final initial = store.runtime.profile;
    final active = initial.currencies.where((currency) => currency.isActive).toList();
    expect(active, isNotEmpty);
    final firstCurrencies = initial.currencies.map((currency) =>
        currency.copyWith(isActive: currency.code == active.first.code)).toList();
    final secondCurrencies = initial.currencies.map((currency) =>
        currency.copyWith(isActive: currency.code == active.last.code)).toList();
    final first = initial.copyWith(
      currencies: firstCurrencies,
      baseCurrency: active.first.code,
      currency: active.first.code,
      defaultProductCurrency: active.first.code,
      defaultSaleInvoiceCurrency: active.first.code,
      defaultSalePaymentCurrency: active.first.code,
    );
    final second = initial.copyWith(
      currencies: secondCurrencies,
      baseCurrency: active.last.code,
      currency: active.last.code,
      defaultProductCurrency: active.last.code,
      defaultSaleInvoiceCurrency: active.last.code,
      defaultSalePaymentCurrency: active.last.code,
    );
    await _raceProfiles(store, first, second, 'r18-a01-set022');
    final saved = store.runtime.profile;
    final activeCodes = saved.currencies.where((e) => e.isActive).map((e) => e.code).toSet();
    expect(activeCodes, contains(saved.baseCurrency));
    expect(activeCodes, contains(saved.defaultProductCurrency));
    expect(activeCodes, contains(saved.defaultSaleInvoiceCurrency));
    expect(activeCodes, contains(saved.defaultSalePaymentCurrency));
  });
}
