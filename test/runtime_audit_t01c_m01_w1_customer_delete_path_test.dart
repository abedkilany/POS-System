import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/customers/customers_page.dart';
import 'package:ventio/models/customer.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapCustomersPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'customer delete confirmation updates durable identity and active lookup',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const customerId = 'm01-w1-customer-delete-path';
      await store.commerce.addOrUpdateCustomer(
        const Customer(
          id: customerId,
          name: 'M01 W1 Delete Customer',
          phone: '555-3010',
          address: '10 W1 Delete Road',
        ),
      );
      expect(store.commerce.resolveCustomerName(customerId),
          'M01 W1 Delete Customer');

      await tester.pumpWidget(_wrapCustomersPage(CustomersPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final row = find.ancestor(
        of: find.text('M01 W1 Delete Customer'),
        matching: find.byType(ListTile),
      );
      expect(row, findsOneWidget);
      final delete = find.descendant(
        of: row,
        matching: find.byTooltip(
          AppLocalizations.of(tester.element(row)).text('delete'),
        ),
      );
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(tester.element(find.byType(AlertDialog)));
      final confirm = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, tr.text('delete')),
      );
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final customerRows = await db.customSelect(
        'SELECT id, deleted_at FROM customers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(customerRows, hasLength(1));
      expect(customerRows.single.read<String>('id'), customerId);
      expect(customerRows.single.read<String>('deleted_at'), isNotEmpty);
      expect(
        store.commerce.customers.any((customer) => customer.id == customerId),
        isFalse,
      );
      expect(store.commerce.resolveCustomerName(customerId),
          AppStore.walkInCustomerName);

      final deleteEvents = await db.customSelect(
        "SELECT entity_type, entity_id, operation, payload_json FROM sync_events "
        "WHERE entity_type = 'customer' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(deleteEvents, hasLength(1));
      expect(deleteEvents.single.read<String>('entity_type'), 'customer');
      expect(deleteEvents.single.read<String>('entity_id'), customerId);
      expect(deleteEvents.single.read<String>('operation'), 'delete');
      final payload = jsonDecode(
        deleteEvents.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(payload['id'], customerId);
      expect(payload['deletedAt'], isNotEmpty);
    },
  );
}
