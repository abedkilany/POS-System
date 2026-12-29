import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/features/sales/serialized_quick_product_pages_writer.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _quickPagesKey = 'sale_quick_product_pages_v1';

Widget _salesHost(AppStore store,
        {SerializedQuickProductPagesWriter? writer}) =>
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: SalesPage(store: store, quickProductPagesWriter: writer),
    );

List<Map<String, Object?>> _pageRows(String raw) =>
    (jsonDecode(raw) as List<dynamic>)
        .map((row) => Map<String, Object?>.from(row as Map))
        .toList(growable: false);

void main() {
  test(
    'AUD-T01C-A07-SAL014-CONCURRENCY distinct quick-grid snapshots persist in invocation order',
    () async {
      final firstWriteStarted = Completer<void>();
      final releaseFirstWrite = Completer<void>();
      final writes = <String>[];
      var activeWrites = 0;
      var maximumActiveWrites = 0;

      final writer = SerializedQuickProductPagesWriter((snapshot) async {
        activeWrites += 1;
        if (activeWrites > maximumActiveWrites) {
          maximumActiveWrites = activeWrites;
        }
        writes.add(snapshot);
        if (writes.length == 1) {
          firstWriteStarted.complete();
          await releaseFirstWrite.future;
        }
        activeWrites -= 1;
      });

      const firstSnapshot = '[{"name":"first","slots":[]}]';
      const laterSnapshot = '[{"name":"latest","slots":[]}]';
      final first = writer.save(firstSnapshot);
      await firstWriteStarted.future;
      final later = writer.save(laterSnapshot);
      await Future<void>.delayed(Duration.zero);

      expect(writes, <String>[firstSnapshot]);
      expect(maximumActiveWrites, 1);

      releaseFirstWrite.complete();
      await Future.wait<void>(<Future<void>>[first, later]);

      expect(writes, <String>[firstSnapshot, laterSnapshot]);
      expect(maximumActiveWrites, 1);
    },
  );

  testWidgets(
    'AUD-T01C-A07-SAL014-UI two overlapping Sales layout saves keep the latest complete SQLite snapshot',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await LocalDatabaseService.setString(
        _quickPagesKey,
        jsonEncode(<Map<String, Object?>>[
          <String, Object?>{
            'name': 'Initial page',
            'slots': List<Map<String, Object?>>.generate(
              12,
              (_) => <String, Object?>{
                'productId': null,
                'shortName': null,
              },
            ),
          },
        ]),
      );

      final firstWriteStarted = Completer<void>();
      final releaseFirstWrite = Completer<void>();
      final secondWriteCompleted = Completer<void>();
      final snapshots = <List<Map<String, Object?>>>[];
      final writer = SerializedQuickProductPagesWriter((snapshot) async {
        final index = snapshots.length;
        snapshots.add(_pageRows(snapshot));
        if (index == 0) {
          firstWriteStarted.complete();
          await releaseFirstWrite.future;
        }
        await LocalDatabaseService.setString(_quickPagesKey, snapshot);
        if (index == 1) secondWriteCompleted.complete();
      });

      await tester.pumpWidget(_salesHost(store, writer: writer));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ActionChip, tr.text('page')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await firstWriteStarted.future;

      await tester.tap(find.widgetWithText(TextButton, tr.text('edit_layout')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ActionChip, tr.text('page')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(snapshots, hasLength(1));
      expect(snapshots.single, hasLength(2));

      releaseFirstWrite.complete();
      await secondWriteCompleted.future;
      expect(snapshots, hasLength(2));
      expect(snapshots.last, hasLength(3));

      final db = SqliteMigrationManager.database!;
      final saved = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(_quickPagesKey)],
      ).getSingle();
      expect(_pageRows(saved.read<String>('value')), hasLength(3));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await store.runtime.prepareForShutdown();
      store.dispose();
      await support.shutdownPhase5SqliteStoreForTesting();

      final persistence =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(persistence.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      store = AppStore();
      await store.runtime.initialize();
      addTearDown(() async {
        await store.runtime.prepareForShutdown();
        store.dispose();
      });

      await tester.pumpWidget(_salesHost(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reloadedTr =
          AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.text('${reloadedTr.text('page')} 3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AUD-T01C-A07-SAL014-PERMISSIONS view-only actor cannot enter quick-grid edit mode or change SQLite layout',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      const initial =
          '[{"name":"Authorized layout","slots":[{"productId":null,"shortName":null}]}]';
      await LocalDatabaseService.setString(_quickPagesKey, initial);
      var writeCount = 0;
      final writer = SerializedQuickProductPagesWriter((snapshot) async {
        writeCount += 1;
        await LocalDatabaseService.setString(_quickPagesKey, snapshot);
      });

      await tester.pumpWidget(_salesHost(store, writer: writer));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'a07-sal014-view-only',
          fullName: 'A07 view only',
          username: 'a07-sal014-view-only',
          passwordHash: '',
          roleId: 'a07-sal014-view-only-role',
        ),
        currentRole: 'a07-sal014-view-only-role',
        permissions: const <String>{'sales.view'},
        rememberLogin: false,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final editLayout =
          find.widgetWithText(TextButton, tr.text('edit_layout'));
      expect(editLayout, findsOneWidget);
      expect(tester.widget<TextButton>(editLayout).onPressed, isNull);
      await tester.tap(editLayout);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(_quickPagesKey)],
      ).getSingle();
      expect(persisted.read<String>('value'), initial);
      expect(writeCount, 0);
      expect(find.widgetWithText(FilledButton, tr.text('save')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
