import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Product _product(String name) => Product(
      id: 'm03-backup-product', code: 'M03-COFFEE', name: name,
      price: 14, cost: 8, stock: 3, category: 'M03 backup fixture',
    );

Customer _customer(String name) => Customer(
      id: 'm03-backup-customer', name: name, phone: '', address: '',
    );

Future<AppLocalizations> _openAction(
  WidgetTester tester,
  Future<void> Function(BuildContext) action,
) async {
  m03UseWideView(tester);
  await tester.pumpWidget(m03App(Scaffold(body: Builder(builder: (context) {
    return TextButton(onPressed: () => action(context), child: const Text('Open Settings action'));
  }))));
  await tester.pumpAndSettle();
  final control = find.widgetWithText(TextButton, 'Open Settings action');
  final tr = AppLocalizations.of(tester.element(control));
  await tester.tap(control);
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
  return tr;
}

Future<void> _authorizeRestore(M03Fixture fixture) async {
  expect(await fixture.store.security.authorizeSensitiveAction(
    action: SensitiveAction.backupRestore,
    password: M03Fixture.ownerPassword,
  ), isTrue);
}

Future<Map<String, Object?>> _productRow(M03Fixture fixture) async =>
    (await fixture.database.customSelect('''
      SELECT id, code, name, price FROM products
       WHERE id = 'm03-backup-product'
    ''').getSingle()).data;

Future<String> _customerName(M03Fixture fixture) async =>
    (await fixture.database.customSelect('''
      SELECT name FROM customers WHERE id = 'm03-backup-customer'
    ''').getSingle()).read<String>('name');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M03 Settings backup writes the saved catalog and commerce fixtures to the selected file',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.catalog.addOrUpdateProduct(_product('Exported coffee'));
    await fixture.store.commerce.addOrUpdateCustomer(_customer('Exported customer'));
    final folder = Directory.systemTemp.createTempSync('m03-backup-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final output = File('${folder.path}/selected.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    final tr = await _openAction(tester, (context) => SettingsBackupActions.downloadBackupFile(context, fixture.store));
    const backupPassword = 'M03BackupFixture42';
    await tester.enterText(find.byType(TextField), backupPassword);
    final encoded = await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, tr.text('continue')));
      return m03ReadWrittenJson(output);
    });
    await tester.pumpAndSettle();
    expect(encoded, isA<Map<String, dynamic>>());
    expect(picker.requests.single, matches(RegExp(r'^ventio_backup_\d+\.json$')));
    final backup = jsonDecode(fixture.store.recovery.decryptBackupJson(
      output.readAsStringSync(), backupPassword,
    )) as Map<String, dynamic>;
    final product = (backup['products'] as List<dynamic>).singleWhere((item) => item['id'] == 'm03-backup-product');
    final customer = (backup['customers'] as List<dynamic>).singleWhere((item) => item['id'] == 'm03-backup-customer');
    expect([product['code'], product['name'], product['price']], [
      'M03-COFFEE', 'Exported coffee', 14,
    ]);
    expect(customer['name'], 'Exported customer');
    expect(await _customerName(fixture), 'Exported customer');
    expect((await _productRow(fixture))['name'], 'Exported coffee');
  });

  testWidgets('M03 cancelling the Settings backup password prompt leaves the picker and filesystem untouched',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final folder = Directory.systemTemp.createTempSync('m03-cancel-backup-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final output = File('${folder.path}/cancel.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    final tr = await _openAction(tester, (context) => SettingsBackupActions.downloadBackupFile(context, fixture.store));
    await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(picker.requests, isEmpty);
    expect(output.existsSync(), isFalse);
  });

  testWidgets('M03 recovery identity export requires confirmation and writes only the owning identity',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const recoveryKey = 'RK-M03-AUDIT-FIXTURE';
    await fixture.store.runtime.updateIdentityDuringSetup(
      fixture.store.runtime.identity.copyWith(recoveryKey: recoveryKey),
    );
    await fixture.store.catalog.addOrUpdateProduct(_product('Exclude from identity file'));
    final folder = Directory.systemTemp.createTempSync('m03-recovery-identity-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final output = File('${folder.path}/identity.json');
    final picker = M03SavePicker(output.path);
    m03UsePicker(picker);
    final tr = await _openAction(tester, (context) => SettingsBackupActions.downloadRecoveryFile(context, fixture.store));
    final download = find.widgetWithText(FilledButton, tr.text('download_recovery_file'));
    expect(tester.widget<FilledButton>(download).onPressed, isNull);
    expect(picker.requests, isEmpty);
    expect(output.existsSync(), isFalse);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    final contents = await tester.runAsync(() async {
      await tester.tap(download);
      return m03ReadWrittenJson(output);
    }) as Map<String, dynamic>;
    await tester.pumpAndSettle();
    expect(picker.requests.single, startsWith('ventio_recovery_ST-M03AUDIT_'));
    expect(contents['format'], 'ventio_store_recovery_file');
    expect(contents['storeId'], 'ST-M03AUDIT');
    expect(contents['branchId'], 'BR-M03AUDIT');
    expect(contents.containsKey('products'), isFalse);
    final consumed = fixture.store.recovery.parseRecoveryFileJson(output.readAsStringSync());
    expect(consumed['storeId'], 'ST-M03AUDIT');
    expect(consumed['branchId'], 'BR-M03AUDIT');
    expect(consumed['recoveryKey'], recoveryKey);
  });

  test('M03 selected product restore persists the fixture product while the unselected customer remains',
      () async {
    final fixture = await M03Fixture.open();
    await fixture.store.catalog.addOrUpdateProduct(_product('Live coffee'));
    await fixture.store.commerce.addOrUpdateCustomer(_customer('Live customer'));
    final raw = jsonEncode({
      'products': [_product('Restored coffee').toJson()],
      'customers': [_customer('Backup customer').toJson()],
    });
    await _authorizeRestore(fixture);
    await fixture.store.recovery.importBackupJson(raw, selectedSectionIds: {'products'});
    expect(await _productRow(fixture), {
      'id': 'm03-backup-product', 'code': 'M03-COFFEE', 'name': 'Restored coffee',
      'price': 14,
    });
    expect(await _customerName(fixture), 'Live customer');
    expect(fixture.store.catalog.products.singleWhere((item) => item.id == 'm03-backup-product').name, 'Restored coffee');
    expect(fixture.store.commerce.customers.singleWhere((item) => item.id == 'm03-backup-customer').name, 'Live customer');
  });

  test('M03 failed second selected restore section rolls back the preceding product replacement',
      () async {
    final fixture = await M03Fixture.open();
    await fixture.store.catalog.addOrUpdateProduct(_product('Live coffee'));
    await fixture.store.commerce.addOrUpdateCustomer(_customer('Live customer'));
    final before = await _productRow(fixture);
    final queueBefore = (await fixture.database.customSelect(
      'SELECT id, change_id, target, status FROM sync_queue ORDER BY id',
    ).get()).map((row) => row.data).toList();
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_restore_reject_customer
      BEFORE INSERT ON customers WHEN NEW.id = 'm03-backup-customer'
      BEGIN SELECT RAISE(ABORT, 'M03 injected customer write failure'); END;
    ''');
    try {
      await _authorizeRestore(fixture);
      await expectLater(
        fixture.store.recovery.importBackupJson(jsonEncode({
          'products': [_product('Replacement coffee').toJson()],
          'customers': [_customer('Replacement customer').toJson()],
        }), selectedSectionIds: {'products', 'customers'}),
        throwsA(predicate<Object>((error) => error.toString().contains('M03 injected customer write failure'))),
      );
      expect(await _productRow(fixture), before);
      expect(await _customerName(fixture), 'Live customer');
      expect(fixture.store.catalog.products.singleWhere((item) => item.id == 'm03-backup-product').name, 'Live coffee');
      expect(fixture.store.commerce.customers.singleWhere((item) => item.id == 'm03-backup-customer').name, 'Live customer');
      expect((await fixture.database.customSelect(
        'SELECT id, change_id, target, status FROM sync_queue ORDER BY id',
      ).get()).map((row) => row.data), queueBefore);
    } finally {
      await fixture.database.customStatement('DROP TRIGGER m03_restore_reject_customer');
    }
  });
}
