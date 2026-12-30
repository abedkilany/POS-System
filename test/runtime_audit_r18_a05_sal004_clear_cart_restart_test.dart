import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'runtime_audit_t01c_m03_fixture.dart';

const _activeSaleDraftKey = 'sale_active_draft_v1';
const _quickPagesKey = 'sale_quick_product_pages_v1';
const _heldSalesKey = 'sale_held_carts_v1';

Widget _salesHost(AppStore store,
        {ValueChanged<Future<bool> Function()?>? onExitGuardChanged}) =>
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: SalesPage(
        store: store,
        onExitGuardChanged: onExitGuardChanged,
      ),
    );

Future<Map<String, int>> _businessCounts() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, int>{};
  for (final table in <String>['sales', 'sale_items', 'stock_movements']) {
    final row = await db
        .customSelect('SELECT COUNT(*) AS count FROM $table')
        .getSingle();
    result[table] = row.read<int>('count');
  }
  return result;
}

Future<Object?> _readCartValue(String key) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return jsonDecode(row.read<String>('value'));
}

Future<Map<String, dynamic>> _activeDraft() async =>
    (await _readCartValue(_activeSaleDraftKey)) as Map<String, dynamic>;

void main() {
  testWidgets(
    'AUD-T01C-R18-A05-SAL004-RESTART cleared cart stays empty after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('r18-sal004-'),
      ))!;
      final database = File('${directory.path}/sales.sqlite');
      final secureValues = <String, String>{};
      Future<M03Fixture> open({bool preserve = false}) => M03Fixture.open(
        file: database,
        secureStorageValues: secureValues,
        preserveExistingIdentity: preserve,
      );
      var fixture = (await tester.runAsync(open))!;
      addTearDown(() async {
        await fixture.close();
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      var store = fixture.store;
      Future<bool> Function()? exitGuard;
      final product = support.phase5Product(
        id: 'r18-a05-sal004-clear-restart-product',
        code: 'R18-A05-SAL004',
        name: 'Clear and reopen probe',
        stock: 3,
      );
      await store.catalog.addOrUpdateProduct(product);
      await LocalDatabaseService.setString(
        _quickPagesKey,
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'name': 'Favorites',
            'slots': <Map<String, Object?>>[
              <String, Object?>{
                'productId': product.id,
                'shortName': null,
              },
            ],
          },
        ]),
      );

      await tester.pumpWidget(_salesHost(
        store,
        onExitGuardChanged: (guard) => exitGuard = guard,
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final businessBefore = await _businessCounts();
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);

      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);
      expect((await _activeDraft())['items'], hasLength(1));

      expect(exitGuard, isNotNull);
      final held = exitGuard!();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(OutlinedButton, tr.text('hold_cart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await held;
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      final heldBeforeClear = (await _readCartValue(_heldSalesKey)) as List<dynamic>;
      expect(heldBeforeClear, hasLength(1));
      expect(
        ((heldBeforeClear.single as Map<String, dynamic>)['items']
                as List<dynamic>)
            .single['productId'],
        product.id,
      );

      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, tr.text('clear_cart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('clear')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect((await _activeDraft())['items'], isEmpty);
      expect(await _businessCounts(), businessBefore);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(() => open(preserve: true)))!;
      store = fixture.store;
      await tester.pumpWidget(_salesHost(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.text('${reopenedTr.text('items')}: 0'), findsOneWidget);
      expect((await _activeDraft())['items'], isEmpty);
      final heldAfterReopen = (await _readCartValue(_heldSalesKey)) as List<dynamic>;
      expect(heldAfterReopen, hasLength(1));
      expect(
        ((heldAfterReopen.single as Map<String, dynamic>)['items']
                as List<dynamic>)
            .single['productId'],
        product.id,
      );
      expect(await _businessCounts(), businessBefore);
      expect(tester.takeException(), isNull);
    },
  );
}
