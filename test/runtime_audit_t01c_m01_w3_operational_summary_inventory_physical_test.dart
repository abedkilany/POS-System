import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT017-PHYSICAL-READS-WRITES
  testWidgets('operational report stock alert reflects its durable product row',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-rpt017-physical-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-RPT017-PHYSICAL',
        name: 'Operational summary low stock item',
        stock: 2,
        price: 19,
        cost: 8,
      ),
    );

    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, code, name, stock, low_stock_threshold, track_stock '
      'FROM products WHERE id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    expect(persisted.read<String>('id'), productId);
    expect(persisted.read<String>('code'), 'M01-W3-RPT017-PHYSICAL');
    expect(persisted.read<String>('name'), 'Operational summary low stock item');
    expect(persisted.read<double>('stock'), 2);
    expect(persisted.read<int>('low_stock_threshold'), 5);
    expect(persisted.read<int>('track_stock'), 1);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ReportsPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
    expect(find.text(tr.text('stock_alerts')), findsOneWidget);
    expect(find.text('Operational summary low stock item'), findsOneWidget);
    expect(find.text('M01-W3-RPT017-PHYSICAL'), findsOneWidget);
    expect(find.text('2.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
