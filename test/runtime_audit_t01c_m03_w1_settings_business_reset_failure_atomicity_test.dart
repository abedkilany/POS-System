import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Finder _field(String label) => find.byWidgetPredicate(
      (widget) =>
          widget is TextField && widget.decoration?.labelText == label,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Settings business reset failure leaves durable product preimage and cleared runtime state',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      m03UseWideView(tester);
      m03UsePicker(M03SavePicker(null));
      const productId = 'm03-w1-settings-reset-failure-product';
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'M03-SETTINGS-RESET-FAILURE',
          name: 'Settings reset durable preimage',
          price: 12,
          cost: 5,
          stock: 0,
          category: 'M03 settings reset failure',
        ),
      );
      final beforeDeviceId = fixture.store.runtime.identity.deviceId;
      final queueBefore =
          LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey);
      expect(jsonDecode(queueBefore ?? '[]'), isNotEmpty);
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_w1_fail_settings_reset_products_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'products_v4'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected Settings reset products failure');
        END;
      ''');

      await tester.pumpWidget(m03App(SettingsPage(
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
        store: fixture.store,
      )));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(SettingsPage)));
      await tester.tap(find.text(tr.text('settings_backups')));
      await tester.pumpAndSettle();
      final resetButton =
          find.widgetWithText(FilledButton, tr.text('reset_all_data'));
      await tester.ensureVisible(resetButton);
      await tester.pumpAndSettle();
      await tester.tap(resetButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('continue')));
      await tester.pumpAndSettle();

      await tester.enterText(_field(tr.text('backup_password')), M03Fixture.ownerPassword);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('continue')));
      await tester.pumpAndSettle();
      final resetToken =
          tester.widget<SelectableText>(find.byType(SelectableText)).data!;
      await tester.enterText(_field(tr.text('reset_token')), resetToken);
      await tester.enterText(_field(tr.text('admin_password')), M03Fixture.ownerPassword);
      await tester.enterText(_field(tr.text('type_confirm')), 'CONFIRM');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('verify')));
      await tester.pumpAndSettle();

      await tester.enterText(_field(tr.text('type_confirm_again')), 'CONFIRM');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('erase_everything')));
      await tester.pump();
      expect(tester.takeException().toString(),
          contains('M03 injected Settings reset products failure'));

      final productsRow = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle();
      final persistedProducts =
          jsonDecode(productsRow.read<String>('value')) as List<dynamic>;
      final identityRow = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      final persistedIdentity =
          jsonDecode(identityRow.read<String>('value')) as Map<String, dynamic>;
      final queueAfter =
          LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey);

      expect(persistedProducts.single['id'], productId);
      expect(persistedProducts.single['name'], 'Settings reset durable preimage');
      expect(fixture.store.catalog.products, isEmpty);
      expect(fixture.store.runtime.identity.deviceId, isNot(beforeDeviceId));
      expect(persistedIdentity['deviceId'], isNot(beforeDeviceId));
      expect(fixture.store.sync.queue, isEmpty);
      expect(jsonDecode(queueAfter ?? '[]'), isEmpty);
      expect(queueBefore, isNotNull);
    },
  );
}
