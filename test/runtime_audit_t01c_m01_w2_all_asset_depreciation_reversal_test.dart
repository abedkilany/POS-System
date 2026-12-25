import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-ACC019-REVERSAL all-assets depreciation reversal preserves linked equal-and-opposite journal history',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final assetAccount = await AccountingService.createAccount(
        code: 'M019901',
        name: 'M01 W2 depreciation reversal asset',
        type: 'asset',
        normalBalance: 'debit',
        subtype: 'fixed_equipment',
      );
      await AccountingService.createFixedAsset(
        code: 'M01-W2-ACC019-REVERSAL',
        name: 'M01 W2 depreciation reversal asset',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2044, 1, 1),
        purchaseValue: 120,
        usefulLifeMonths: 3,
        assetAccountId: assetAccount.id,
        paymentAccountId: 'acc_cash',
        storeId: 'store-1',
        branchId: 'main',
      );
      final asset = await db.customSelect(
        "SELECT id FROM fixed_assets WHERE code = 'M01-W2-ACC019-REVERSAL'",
      ).getSingle();
      final assetId = asset.read<String>('id');

      expect(
        await AccountingService.runDepreciationForAllAssets(
          throughDate: DateTime.utc(2044, 2, 28),
        ),
        2,
      );
      final schedule = await db.customSelect(
        '''
        SELECT id, journal_entry_id, period_key, amount
        FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = ''
        ORDER BY period_key
        ''',
        variables: <Variable<Object>>[Variable<String>(assetId)],
      ).get();
      expect(schedule, hasLength(2));
      final originalJournalId = schedule.first.read<String>('journal_entry_id');
      final chunks = await store.sync.exportSnapshotChunks(
        sectionIds: <String>{UnifiedSnapshotCatalog.cashAndAccounting.id},
      );
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      List<Map<String, dynamic>> payloadRows(String key) =>
          (payload[key] as List<dynamic>)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList(growable: false);
      final snapshotEntry = payloadRows('journalEntries').singleWhere(
        (row) => row['id'] == originalJournalId,
      );
      expect(snapshotEntry['status'], 'posted');
      expect(snapshotEntry['reference_type'], 'fixed_asset_depreciation');
      expect(
        snapshotEntry['reference_id'],
        schedule.first.read<String>('id'),
      );
      final snapshotLines = payloadRows('journalLines')
          .where((row) => row['entry_id'] == originalJournalId)
          .toList(growable: false);
      expect(snapshotLines, hasLength(2));
      final depreciationAmount =
          (schedule.first.read<num>('amount')).toDouble();
      final snapshotDebit = snapshotLines.fold<double>(
        0,
        (sum, row) => sum + (row['debit'] as num).toDouble(),
      );
      final snapshotCredit = snapshotLines.fold<double>(
        0,
        (sum, row) => sum + (row['credit'] as num).toDouble(),
      );
      expect(snapshotDebit, depreciationAmount);
      expect(snapshotCredit, depreciationAmount);
      final originalLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(originalJournalId)],
      ).get();
      expect(originalLines, hasLength(2));
      final scheduledAmount = (schedule.first.read<num>('amount')).toDouble();
      expect(
        originalLines.any(
          (line) =>
              (line.read<num>('debit')).toDouble() == scheduledAmount &&
              (line.read<num>('credit')).toDouble() == 0,
        ),
        isTrue,
      );
      expect(
        originalLines.any(
          (line) =>
              (line.read<num>('debit')).toDouble() == 0 &&
              (line.read<num>('credit')).toDouble() == scheduledAmount,
        ),
        isTrue,
      );

      await AccountingService.reverseEntryForReference(
        referenceType: 'fixed_asset_depreciation',
        referenceId: schedule.first.read<String>('id'),
        reason: 'M01 W2 audit depreciation reversal fixture',
      );

      final reversal = await db.customSelect(
        "SELECT id, status FROM journal_entries "
        "WHERE reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'",
        variables: <Variable<Object>>[Variable<String>(originalJournalId)],
      ).getSingle();
      final reversedLines = await db.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(reversal.read<String>('id'))],
      ).get();
      expect(reversedLines, hasLength(originalLines.length));
      for (var index = 0; index < originalLines.length; index++) {
        expect(
          reversedLines[index].read<String>('account_id'),
          originalLines[index].read<String>('account_id'),
        );
        expect(
          (reversedLines[index].read<num>('debit')).toDouble(),
          (originalLines[index].read<num>('credit')).toDouble(),
        );
        expect(
          (reversedLines[index].read<num>('credit')).toDouble(),
          (originalLines[index].read<num>('debit')).toDouble(),
        );
      }
      final preservedSchedule = await db.customSelect(
        '''
        SELECT amount, journal_entry_id FROM fixed_asset_depreciation
        WHERE id = ? AND asset_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(schedule.first.read<String>('id')),
          Variable<String>(assetId),
        ],
      ).getSingle();
      expect(
        preservedSchedule.read<String>('journal_entry_id'),
        originalJournalId,
      );
      expect(
        (preservedSchedule.read<num>('amount')).toDouble(),
        (schedule.first.read<num>('amount')).toDouble(),
      );
    },
  );
}
