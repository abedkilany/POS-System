import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapPurchasesPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: child,
    );

Future<void> _setPurchasesViewer(AppStore store) async {
  const grants = <String>{AppPermission.purchasesView};
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w1-purchase-viewer',
      fullName: 'M01 W1 purchase viewer',
      username: 'm01-w1-purchase-viewer',
      roleId: 'm01-w1-purchase-viewer-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 purchase viewer',
    permissions: grants,
    rememberLogin: false,
  );
}

Future<Map<String, dynamic>> _purchaseRow(String id) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT id, status, deleted_at, payload_json '
    'FROM purchases WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).get();
  if (rows.length != 1) return <String, dynamic>{'count': rows.length};
  return <String, dynamic>{
    'count': rows.length,
    'id': rows.single.read<String>('id'),
    'status': rows.single.read<String>('status'),
    'deleted_at': rows.single.read<String>('deleted_at'),
    'payload': jsonDecode(rows.single.read<String>('payload_json')),
  };
}

Finder _purchaseCard(String purchaseNo) => find.ancestor(
      of: find.text(purchaseNo),
      matching: find.byType(Card),
    );

Future<(AppStore, Purchase)> _storeWithDraftPurchase(
  WidgetTester tester, {
  required bool asViewer,
}) async {
  final result = (await tester.runAsync(() async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: asViewer
            ? 'm01-w1-purchase-delete-view-product'
            : 'm01-w1-purchase-delete-product',
        code: asViewer ? 'M01-W1-PUR-VIEW' : 'M01-W1-PUR-DELETE',
        name: 'M01 W1 draft purchase item',
        stock: 0,
        price: 9,
        cost: 4,
      ),
    );
    final productId = asViewer
        ? 'm01-w1-purchase-delete-view-product'
        : 'm01-w1-purchase-delete-product';
    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01-w1-purchase-delete-supplier',
      supplierName: 'M01 W1 draft purchase supplier',
      receiveNow: false,
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'M01 W1 draft purchase item',
          quantity: 2,
          unitCost: 4,
        ),
      ],
    );
    if (asViewer) await _setPurchasesViewer(store);
    return (store, purchase);
  }))!;
  return result;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'deleting a draft purchase soft-deletes and records one sync event',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = await _storeWithDraftPurchase(tester, asViewer: false);
      await tester.pumpWidget(
        _wrapPurchasesPage(PurchasesPage(store: setup.$1)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      final card = _purchaseCard(setup.$2.purchaseNo);
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(actions, findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final delete = find.text(tr.text('delete_draft_purchase'));
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final confirm = find.byKey(
        const ValueKey('PurchaseDeleteDraftConfirmButton'),
      );
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persisted = await tester.runAsync(
        () => _purchaseRow(setup.$2.id),
      );
      expect(persisted, isNotNull);
      expect(persisted!['count'], 1);
      expect(persisted['id'], setup.$2.id);
      expect(persisted['status'], 'Draft');
      expect(persisted['deleted_at'], isNotEmpty);
      final payload = persisted['payload'] as Map<String, dynamic>;
      expect(payload['id'], setup.$2.id);
      expect(payload['status'], 'Draft');
      expect(payload['deletedAt'], isNotNull);
      final events = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT entity_type, entity_id, operation, payload_json "
            "FROM sync_events WHERE entity_type = 'purchase' "
            "AND entity_id = ? AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).get());
      expect(events, isNotNull);
      expect(events, hasLength(1));
      expect(events!.single.read<String>('entity_type'), 'purchase');
      expect(events.single.read<String>('entity_id'), setup.$2.id);
      expect(events.single.read<String>('operation'), 'delete');
      final syncPayload = jsonDecode(
        events.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(syncPayload, payload);
      expect(_purchaseCard(setup.$2.purchaseNo), findsNothing);
      final versionBeforeReplay = await tester.runAsync(() async {
        final row = await SqliteMigrationManager.database!.customSelect(
          'SELECT version FROM purchases WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
        ).getSingle();
        await setup.$1.commerce.deleteDraftPurchase(setup.$2.id);
        return row.read<int>('version');
      });
      final afterReplay = await tester.runAsync(
        () => _purchaseRow(setup.$2.id),
      );
      final replayVersion = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            'SELECT version FROM purchases WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      expect(replayVersion!.read<int>('version'), versionBeforeReplay);
      final replayDeleteEvents = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT COUNT(*) AS total FROM sync_events "
            "WHERE entity_type = 'purchase' AND entity_id = ? "
            "AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      expect(afterReplay!['deleted_at'], isNotEmpty);
      expect(replayDeleteEvents!.read<int>('total'), 1);
    },
  );

  testWidgets(
    'failed draft deletion rolls back business and outbox then retries once',
    (tester) async {
      final setup = await _storeWithDraftPurchase(tester, asViewer: false);
      final database = SqliteMigrationManager.database!;
      await tester.runAsync(() => database.customStatement('''
        CREATE TEMP TRIGGER m01_w1_abort_purchase_delete_sync
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type='purchase' AND NEW.entity_id='${setup.$2.id}'
          AND NEW.operation='delete'
        BEGIN SELECT RAISE(ABORT,'injected purchase delete outbox failure'); END;
      '''));
      await tester.runAsync(() async {
        await expectLater(
          setup.$1.commerce.deleteDraftPurchase(setup.$2.id),
          throwsA(anything),
        );
      });
      final afterFailure = await tester.runAsync(
        () => _purchaseRow(setup.$2.id),
      );
      expect(afterFailure!['deleted_at'], isEmpty);
      expect(
        setup.$1.commerce.purchases.singleWhere((p) => p.id == setup.$2.id).isDeleted,
        isFalse,
      );
      final absentEvents = await tester.runAsync(() =>
          database.customSelect(
            "SELECT COUNT(*) AS total FROM sync_events "
            "WHERE entity_type = 'purchase' AND entity_id = ? "
            "AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      final absentPending = await tester.runAsync(() =>
          database.customSelect(
            "SELECT COUNT(*) AS total FROM pending_sync_changes "
            "WHERE entity_type = 'purchase' AND entity_id = ? "
            "AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      expect(absentEvents!.read<int>('total'), 0);
      expect(absentPending!.read<int>('total'), 0);

      await tester.runAsync(() =>
          database.customStatement('DROP TRIGGER m01_w1_abort_purchase_delete_sync'));
      await tester.runAsync(
        () => setup.$1.commerce.deleteDraftPurchase(setup.$2.id),
      );
      final afterRetry = await tester.runAsync(
        () => _purchaseRow(setup.$2.id),
      );
      final retryVersion = await tester.runAsync(() async =>
          database.customSelect(
            'SELECT version FROM purchases WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      await tester.runAsync(
        () => setup.$1.commerce.deleteDraftPurchase(setup.$2.id),
      );
      final versionAfterReplay = await tester.runAsync(() async =>
          database.customSelect(
            'SELECT version FROM purchases WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      final finalDeleteEvents = await tester.runAsync(() =>
          database.customSelect(
            "SELECT COUNT(*) AS total FROM sync_events "
            "WHERE entity_type = 'purchase' AND entity_id = ? "
            "AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(setup.$2.id)],
          ).getSingle());
      expect(afterRetry!['deleted_at'], isNotEmpty);
      expect(versionAfterReplay!.read<int>('version'), retryVersion!.read<int>('version'));
      expect(finalDeleteEvents!.read<int>('total'), 1);
    },
  );

  testWidgets(
    'purchase viewer cannot access draft deletion action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = await _storeWithDraftPurchase(tester, asViewer: true);
      await tester.pumpWidget(
        _wrapPurchasesPage(PurchasesPage(store: setup.$1)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      expect(setup.$1.security.canViewPurchases, isTrue);
      expect(setup.$1.security.canManagePurchases, isFalse);
      final card = _purchaseCard(setup.$2.purchaseNo);
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(actions, findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('delete_draft_purchase')), findsNothing);
      final persisted = await tester.runAsync(
        () => _purchaseRow(setup.$2.id),
      );
      expect(persisted, isNotNull);
      expect(persisted!['count'], 1);
      expect(persisted['deleted_at'], isEmpty);
    },
  );
}
