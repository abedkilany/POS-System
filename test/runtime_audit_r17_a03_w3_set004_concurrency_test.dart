import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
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
    'AUD-T01C-R17-A03-W3-SET-004-C-01 overlapping legal profile saves persist one full winning snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      final initial = store.runtime.profile;
      final legalSave = initial.copyWith(
        legalName: 'R17 W3 Legal Winner Candidate',
        vatNumber: 'VAT-R17-W3-A',
        taxRegistrationNumber: 'TAX-R17-W3-A',
        commercialRegisterNumber: 'CR-R17-W3-A',
        country: 'Legal-save country',
        governorate: 'Legal-save governorate',
        city: 'Legal-save city',
        address: 'Legal-save address',
      );
      final competingSave = initial.copyWith(
        legalName: 'R17 W3 Competing Legal Snapshot',
        vatNumber: 'VAT-R17-W3-B',
        taxRegistrationNumber: 'TAX-R17-W3-B',
        commercialRegisterNumber: 'CR-R17-W3-B',
        country: 'Competing country',
        governorate: 'Competing governorate',
        city: 'Competing city',
        address: 'Competing address',
      );

      await Future.wait<void>(<Future<void>>[
        store.runtime.updateStoreProfile(
          legalSave,
          requestId: 'r17-a03-w3-set004-legal-save',
        ),
        store.runtime.updateStoreProfile(
          competingSave,
          requestId: 'r17-a03-w3-set004-competing-save',
        ),
      ]);
      await store.runtime.reloadAllAfterDatabaseChange();

      final saved = store.runtime.profile.toJson();
      final durable = await _durableProfileJson();
      expect(durable, isNotNull);
      final durableProfile = StoreProfile.fromJson(
        jsonDecode(durable!) as Map<String, dynamic>,
      );
      final durableJson = durableProfile.toJson();
      expect(saved, anyOf(equals(legalSave.toJson()), equals(competingSave.toJson())));
      expect(durableJson, saved);

      if (saved['legalName'] == legalSave.legalName) {
        expect(saved, legalSave.toJson());
      } else {
        expect(saved, competingSave.toJson());
      }
      expect(LocalDatabaseService.getString('store_profile_v5'), durable);
    },
  );
}
