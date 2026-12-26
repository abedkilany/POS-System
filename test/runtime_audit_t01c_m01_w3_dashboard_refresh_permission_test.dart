import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sale_item.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  testWidgets(
    'AUD-T01C-M01-W3-AUX079 dashboard refresh requires dashboard view permission',
    (tester) async {
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w3-aux079-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W3-AUX079',
        name: 'Dashboard permission fixture',
        stock: 0,
        cost: 4,
      ));
      final sale = await store.commerce.createSale(
        customerName: 'Dashboard permission customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'Dashboard permission fixture',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      await LocalDatabaseService.setString('dashboard_snapshot_summary_v2', '');
      final sourceBefore = await database.customSelect(
        '''SELECT id, total, status FROM sales WHERE id = ?''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();

      final currentUser = store.security.activeUser!;
      final limitedPermissions = Set<String>.from(AppPermission.all)
        ..remove(AppPermission.dashboardView);
      await store.security.applySessionUser(
        activeUser: currentUser,
        currentRole: 'm01-w3-aux079-limited',
        permissions: limitedPermissions,
        rememberLogin: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: MainShell(
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('DashboardPage')), findsNothing);
      expect(LocalDatabaseService.getString('dashboard_snapshot_summary_v2'), '');

      await tester.pumpWidget(const SizedBox.shrink());
      await store.security.applySessionUser(
        activeUser: currentUser,
        currentRole: 'm01-w3-aux079-authorized',
        permissions: Set<String>.from(AppPermission.all),
        rememberLogin: false,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: MainShell(
            onLocaleChanged: (_) {},
            onThemeModeChanged: (_) {},
            themeMode: ThemeMode.light,
            store: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('DashboardPage')), findsOneWidget);
      final rawCache = LocalDatabaseService.getString('dashboard_snapshot_summary_v2');
      expect(rawCache, isNotNull);
      final cache = jsonDecode(rawCache!) as Map<String, dynamic>;
      final summary = cache['summary'] as Map<String, dynamic>;
      expect(cache['storeId'], store.runtime.identity.storeId);
      expect(summary['todaySalesTotal'], 20);

      final sourceAfter = await database.customSelect(
        '''SELECT id, total, status FROM sales WHERE id = ?''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(sourceAfter.data, sourceBefore.data);
      expect(tester.takeException(), isNull);
    },
  );
}
