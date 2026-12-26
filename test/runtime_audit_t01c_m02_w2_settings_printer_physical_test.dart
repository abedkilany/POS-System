import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/print_settings.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-SET-012-PH-02 Settings printer save persists exact invoice defaults',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      await store.security.applySessionUser(
        activeUser: store.security.activeUser!.copyWith(
          roleId: 'w2-print-settings-manager',
          extraPermissions: const <String>{
            AppPermission.settingsView,
            AppPermission.settingsManage,
          },
        ),
        currentRole: 'W2 Print Settings Manager',
        permissions: const <String>{
          AppPermission.settingsView,
          AppPermission.settingsManage,
        },
        rememberLogin: false,
      );
      final db = SqliteMigrationManager.database!;
      final syncEventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: SettingsPage(
          onLocaleChanged: (_) {},
          onThemeModeChanged: (_) {},
          themeMode: ThemeMode.light,
          store: store,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Printers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Print settings'), findsAtLeastNWidgets(1));
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      final expected = store.runtime.profile.printSettings
          .forDocument(PrintDocumentKeys.salesInvoice);
      expect(expected.format, PrintDocumentKeys.defaultFormatFor(
        PrintDocumentKeys.salesInvoice,
      ));
      expect(expected.printerId, isEmpty);
      expect(expected.directPrint, isFalse);
      expect(expected.copies, 1);

      final authoritativeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final mirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final authoritative =
          jsonDecode(authoritativeRow.read<String>('value'))
              as Map<String, dynamic>;
      final mirror = jsonDecode(mirrorRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(authoritative, mirror);
      final printSettings = mirror['printSettings'] as Map<String, dynamic>;
      final documents = printSettings['documents'] as Map<String, dynamic>;
      final invoice = documents[PrintDocumentKeys.salesInvoice]
          as Map<String, dynamic>;
      expect(invoice['format'], expected.format);
      expect(invoice['printerId'], expected.printerId);
      expect(invoice['directPrint'], expected.directPrint);
      expect(invoice['copies'], expected.copies);

      // AUD-T01C-M02-W2-SET-012-SYNC: trace the UI save into its local outbox.
      final syncEventsAfter = await db.customSelect(
        "SELECT id, payload_json, is_synced FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      ).getSingle();
      final syncEventCountAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(
        syncEventCountAfter.read<int>('n'),
        syncEventsBefore.read<int>('n') + 1,
      );
      final syncPayload = jsonDecode(
        syncEventsAfter.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      final syncPrintSettings = syncPayload['printSettings']
          as Map<String, dynamic>;
      final syncDocuments = syncPrintSettings['documents']
          as Map<String, dynamic>;
      final syncInvoice = syncDocuments[PrintDocumentKeys.salesInvoice]
          as Map<String, dynamic>;
      expect(syncInvoice['format'], expected.format);
      expect(syncInvoice['printerId'], expected.printerId);
      expect(syncInvoice['directPrint'], expected.directPrint);
      expect(syncInvoice['copies'], expected.copies);
      final eventId = syncEventsAfter.read<String>('id');
      final pendingRows = await db.customSelect(
        'SELECT COUNT(*) AS n FROM pending_sync_changes WHERE event_id = ?',
        variables: <Variable<Object>>[Variable<String>(eventId)],
      ).getSingle();
      final queueRows = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(eventId)],
      ).getSingle();
      final expectedPending = syncEventsAfter.read<int>('is_synced') == 0 ? 1 : 0;
      expect(pendingRows.read<int>('n'), expectedPending);
      expect(queueRows.read<int>('n'), expectedPending);
    },
  );

  test(
    'AUD-T01C-M02-W2-SET-012-CON-01 overlapping printer profile saves persist both intents',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: store.security.activeUser!.copyWith(
          roleId: 'w2-print-concurrency-manager',
          extraPermissions: const <String>{AppPermission.settingsManage},
        ),
        currentRole: 'W2 Print Concurrency Manager',
        permissions: const <String>{AppPermission.settingsManage},
        rememberLogin: false,
      );
      await store.sync.ensureLoaded();

      final initialProfile = store.runtime.profile;
      const printerA = PrintPrinterProfile(
        id: 'w2-concurrent-printer-a',
        name: 'W2 Printer A',
        url: 'usb://w2/printer-a',
      );
      const printerB = PrintPrinterProfile(
        id: 'w2-concurrent-printer-b',
        name: 'W2 Printer B',
        url: 'usb://w2/printer-b',
      );
      final initialPrintSettings = initialProfile.printSettings.copyWith(
        printers: const <PrintPrinterProfile>[printerA, printerB],
      );
      await store.runtime.updateStoreProfile(
        initialProfile.copyWith(printSettings: initialPrintSettings),
      );
      final baseline = store.runtime.profile;
      const documentA = PrintDocumentSettings(
        format: PrintPaperFormats.mm58,
        printerId: 'w2-concurrent-printer-a',
        directPrint: false,
        copies: 2,
      );
      const documentB = PrintDocumentSettings(
        format: PrintPaperFormats.mm80,
        printerId: 'w2-concurrent-printer-b',
        directPrint: true,
        copies: 3,
      );
      StoreProfile profileWith(PrintDocumentSettings document) {
        final documents = <String, PrintDocumentSettings>{
          ...baseline.printSettings.documents,
          PrintDocumentKeys.salesInvoice: document,
        };
        return baseline.copyWith(
          printSettings: baseline.printSettings.copyWith(documents: documents),
        );
      }
      final profileA = profileWith(documentA);
      final profileB = profileWith(documentB);
      final db = SqliteMigrationManager.database!;
      final eventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      // Hold the SQLite connection inside a transaction while both profile
      // owners enqueue their writes. Neither save may finish before release.
      final transactionEntered = Completer<void>();
      final releaseTransaction = Completer<void>();
      final heldTransaction = db.transaction(() async {
        transactionEntered.complete();
        await releaseTransaction.future;
      });
      await transactionEntered.future;
      var firstFinished = false;
      var secondFinished = false;
      final firstSave = store.runtime.updateStoreProfile(profileA).then((_) {
        firstFinished = true;
      });
      final secondSave = store.runtime.updateStoreProfile(profileB).then((_) {
        secondFinished = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(firstFinished, isFalse);
      expect(secondFinished, isFalse);
      releaseTransaction.complete();
      await heldTransaction;
      await Future.wait<void>(<Future<void>>[firstSave, secondSave]);
      expect(firstFinished, isTrue);
      expect(secondFinished, isTrue);

      final authoritativeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final mirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final authoritative =
          jsonDecode(authoritativeRow.read<String>('value'))
              as Map<String, dynamic>;
      final mirror = jsonDecode(mirrorRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(authoritative, mirror);
      final durableSettings = mirror['printSettings'] as Map<String, dynamic>;
      final durableDocuments =
          durableSettings['documents'] as Map<String, dynamic>;
      final finalInvoice = durableDocuments[PrintDocumentKeys.salesInvoice]
          as Map<String, dynamic>;
      expect(finalInvoice['format'], documentB.format);
      expect(finalInvoice['printerId'], documentB.printerId);
      expect(finalInvoice['directPrint'], documentB.directPrint);
      expect(finalInvoice['copies'], documentB.copies);

      final eventsAfter = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 2",
      ).get();
      expect(eventsAfter, hasLength(2));
      final observed = <String, Map<String, dynamic>>{};
      for (final event in eventsAfter) {
        final payload = jsonDecode(event.read<String>('payload_json'))
            as Map<String, dynamic>;
        final settings = payload['printSettings'] as Map<String, dynamic>;
        final documents = settings['documents'] as Map<String, dynamic>;
        final invoice = documents[PrintDocumentKeys.salesInvoice]
            as Map<String, dynamic>;
        observed[invoice['format'] as String] = invoice;
      }
      expect(observed.keys, <String>{documentA.format, documentB.format});
      for (final expected in <PrintDocumentSettings>[documentA, documentB]) {
        final actual = observed[expected.format]!;
        expect(actual['printerId'], expected.printerId);
        expect(actual['directPrint'], expected.directPrint);
        expect(actual['copies'], expected.copies);
      }
      expect(
        eventsAfter.length,
        eventsBefore.read<int>('n') + 2,
      );
    },
  );
}
