import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<String?> _durableProfileJson() async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    "SELECT value FROM settings WHERE key = 'store_profile_v5'",
  ).get();
  return rows.isEmpty ? null : rows.single.read<String>('value');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A03-W3-SET-008-C-01 overlapping document-number saves persist one full winning snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      final initial = store.runtime.profile;
      final numberingA = const DocumentNumberingSettings(
        invoicePrefix: 'R17-A-INV-',
        quotePrefix: 'R17-A-QUO-',
        purchasePrefix: 'R17-A-PO-',
        deliveryNotePrefix: 'R17-A-DN-',
        returnPrefix: 'R17-A-RET-',
      );
      final numberingB = const DocumentNumberingSettings(
        invoicePrefix: 'R17-B-INV-',
        quotePrefix: 'R17-B-QUO-',
        purchasePrefix: 'R17-B-PO-',
        deliveryNotePrefix: 'R17-B-DN-',
        returnPrefix: 'R17-B-RET-',
      );
      final profileA = initial.copyWith(documentNumbering: numberingA);
      final profileB = initial.copyWith(documentNumbering: numberingB);

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(
          profileA,
          requestId: 'r17-a03-w3-set008-numbering-a',
        ),
        store.runtime.updateStoreProfile(
          profileB,
          requestId: 'r17-a03-w3-set008-numbering-b',
        ),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile.toJson();
      final durable = await _durableProfileJson();
      expect(durable, isNotNull);
      final durableProfile = StoreProfile.fromJson(
        jsonDecode(durable!) as Map<String, dynamic>,
      );
      expect(saved, anyOf(equals(profileA.toJson()), equals(profileB.toJson())));
      expect(durableProfile.toJson(), saved);
      expect(
        saved['documentNumbering'],
        saved['documentNumbering'] is Map &&
                (saved['documentNumbering'] as Map)['invoicePrefix'] ==
                    numberingA.invoicePrefix
            ? numberingA.toJson()
            : numberingB.toJson(),
      );
    },
  );
}
