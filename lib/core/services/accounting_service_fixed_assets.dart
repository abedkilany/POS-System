part of 'accounting_service_impl.dart';

Future<void> createFixedAsset({
  required String code,
  required String name,
  required String category,
  required DateTime acquisitionDate,
  required double purchaseValue,
  int usefulLifeMonths = 0,
  String assetAccountId = '',
  String paymentAccountId = '',
  bool paidFromCashDrawer = false,
  String currency = 'USD',
  String notes = '',
  String createdBy = '',
  String createdByUserId = '',
  String deviceId = '',
  String storeId = '',
  String branchId = '',
}) async {
  if (!isAvailable) return;
  final amount = _cleanAmount(purchaseValue);
  if (amount <= 0) throw ArgumentError('قيمة شراء الأصل الثابت مطلوبة.');
  final accounts = await readDefaultAccountMap();
  final fixedAssetAccountId = assetAccountId.trim().isNotEmpty
      ? assetAccountId.trim()
      : _requiredAccount(accounts, 'default_fixed_assets_account_id');
  final legacyPaymentAccount = paidFromCashDrawer
      ? ''
      : (paymentAccountId.trim().isNotEmpty
          ? paymentAccountId.trim()
          : _requiredAccount(accounts, 'default_cash_account_id'));
  final fixedAssetAccount = await _accountSnapshot(_db, fixedAssetAccountId);
  if (fixedAssetAccount.type != 'asset' ||
      !fixedAssetAccount.isPostable ||
      !fixedAssetAccount.subtype.startsWith('fixed_') ||
      fixedAssetAccount.subtype == 'fixed_assets') {
    throw StateError(
      'يجب تسجيل الأصل الثابت في حساب تفصيلي مثل السيارات أو المعدات، وليس في حساب الأصول الثابتة الرئيسي.',
    );
  }
  if (!paidFromCashDrawer) {
    await _accountSnapshot(_db, legacyPaymentAccount);
  }

  final nowDate = DateTime.now().toUtc();
  final now = nowDate.toIso8601String();
  final assetId = _newId('asset');
  final normalizedCode = code.trim().isEmpty
      ? 'FA-${DateTime.now().toUtc().microsecondsSinceEpoch}'
      : code.trim().toUpperCase();
  final normalizedName = name.trim().isEmpty ? 'أصل ثابت' : name.trim();
  final normalizedCurrency =
      currency.trim().isEmpty ? 'USD' : currency.trim().toUpperCase();

  await _db.transaction(() async {
    _CashLocationSnapshot? cashDrawer;
    var cashDrawerSessionId = '';
    var creditAccountId = legacyPaymentAccount;

    if (paidFromCashDrawer) {
      cashDrawer = await _openCashDrawerLocationForDevice(
        deviceId: deviceId,
        branchId: branchId,
        database: _db,
      );
      if (cashDrawer == null || cashDrawer.accountId.trim().isEmpty) {
        throw StateError(
          'لا توجد وردية نقدية مفتوحة لدرج هذا الجهاز. افتح وردية قبل شراء أصل نقداً.',
        );
      }
      final sessionRow = await _db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open' ORDER BY opened_at DESC LIMIT 1",
        variables: <Variable<Object>>[Variable<String>(cashDrawer.id)],
      ).getSingleOrNull();
      cashDrawerSessionId = sessionRow?.data['id']?.toString().trim() ?? '';
      if (cashDrawerSessionId.isEmpty) {
        throw StateError(
          'لا توجد وردية نقدية مفتوحة لدرج هذا الجهاز. افتح وردية قبل شراء أصل نقداً.',
        );
      }
      await ensureCashOutflowAllowed(
        cashLocationId: cashDrawer.id,
        amount: amount,
        database: _db,
      );
      creditAccountId = cashDrawer.accountId.trim();
      await _accountSnapshot(_db, creditAccountId);
    }
    if (creditAccountId == fixedAssetAccountId) {
      throw StateError('حساب الدفع لا يمكن أن يكون نفس حساب الأصل الثابت.');
    }

    await _db.customInsert(
      '''
        INSERT INTO fixed_assets
          (id, code, name, category, acquisition_date, purchase_value, useful_life_months,
           asset_account_id, status, notes, created_at, updated_at, store_id, branch_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'active', ?, ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        Variable<String>(assetId),
        Variable<String>(normalizedCode),
        Variable<String>(normalizedName),
        Variable<String>(category.trim()),
        Variable<String>(acquisitionDate.toUtc().toIso8601String()),
        Variable<double>(_roundMoney(amount)),
        Variable<int>(usefulLifeMonths < 0 ? 0 : usefulLifeMonths),
        Variable<String>(fixedAssetAccountId),
        Variable<String>(notes.trim()),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(storeId),
        Variable<String>(branchId),
      ],
    );
    final entryId = await createPostedEntry(
      JournalEntryDraft(
        entryDate: acquisitionDate,
        referenceType: 'fixed_asset',
        referenceId: assetId,
        referenceNo: normalizedCode,
        description: 'اقتناء أصل ثابت: $normalizedName',
        source: 'system',
        createdBy: createdBy,
        storeId: storeId,
        branchId: branchId,
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: fixedAssetAccountId,
            debit: amount,
            credit: 0,
            memo: 'اقتناء أصل ثابت $normalizedCode',
          ),
          JournalLineDraft(
            accountId: creditAccountId,
            debit: 0,
            credit: amount,
            memo: paidFromCashDrawer
                ? 'دفعة نقدية لشراء أصل ثابت $normalizedCode'
                : 'دفعة أصل ثابت $normalizedCode',
          ),
        ],
      ),
      database: _db,
      withinExistingTransaction: true,
    );
    if (entryId.isEmpty) {
      throw StateError('Fixed asset journal entry was not persisted.');
    }

    if (paidFromCashDrawer && cashDrawer != null) {
      final idempotencyKey = 'fixed-asset-cash:$assetId';
      final operationId = 'cashop_fixed_asset_$assetId';
      final operationNo = 'FA-CW-${nowDate.microsecondsSinceEpoch}';
      final cashNotes = notes.trim().isEmpty
          ? 'شراء أصل ثابت: $normalizedCode - $normalizedName'
          : 'شراء أصل ثابت: $normalizedCode - $normalizedName • ${notes.trim()}';
      await _db.customInsert(
        '''
          INSERT INTO cash_operations
            (id, operation_no, operation_type, operation_date, cash_location_id,
             cash_drawer_session_id, amount, currency, journal_entry_id, notes,
             created_by, created_by_user_id, device_id, store_id, branch_id,
             idempotency_key, created_at, updated_at, last_modified_by_device_id)
          VALUES (?, ?, 'cash_withdrawal', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
        variables: <Variable<Object>>[
          Variable<String>(operationId),
          Variable<String>(operationNo),
          Variable<String>(acquisitionDate.toUtc().toIso8601String()),
          Variable<String>(cashDrawer.id),
          Variable<String>(cashDrawerSessionId),
          Variable<double>(_roundMoney(amount)),
          Variable<String>(normalizedCurrency),
          Variable<String>(entryId),
          Variable<String>(cashNotes),
          Variable<String>(createdBy.trim()),
          Variable<String>(createdByUserId.trim()),
          Variable<String>(deviceId.trim()),
          Variable<String>(storeId.trim()),
          Variable<String>(branchId.trim()),
          Variable<String>(idempotencyKey),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId.trim()),
        ],
      );

      final ledger = CashLedgerService(_db);
      await ledger.appendInExistingTransaction(CashLedgerTransaction(
        id: 'cashledger_fixed_asset_$assetId',
        type: 'cash_withdrawal',
        direction: 'out',
        amount: _roundMoney(amount),
        currency: normalizedCurrency,
        cashLocationId: cashDrawer.id,
        cashDrawerSessionId: cashDrawerSessionId,
        referenceType: 'fixed_asset',
        referenceId: assetId,
        referenceNumber: normalizedCode,
        paymentMethod: 'Cash',
        createdBy: createdBy.trim(),
        createdByUserId: createdByUserId.trim(),
        deviceId: deviceId.trim(),
        branchId: branchId.trim(),
        storeId: storeId.trim(),
        notes: cashNotes,
        idempotencyKey: '$idempotencyKey:ledger',
        occurredAt: acquisitionDate.toUtc(),
        createdAt: nowDate,
        updatedAt: nowDate,
        lastModifiedByDeviceId: deviceId.trim(),
      ));

      await applyCashLocationDelta(
        cashLocationId: cashDrawer.id,
        delta: -_roundMoney(amount),
        updatedAt: now,
        database: _db,
      );

      final expectedCash = _roundMoney(
        await calculateCashDrawerExpectedCash(cashDrawerSessionId),
      );
      await _db.customUpdate(
        '''
          UPDATE cash_drawer_sessions
          SET expected_cash = ?, updated_at = ?, revision = revision + 1
          WHERE id = ? AND status = 'open'
          ''',
        variables: <Variable<Object>>[
          Variable<double>(expectedCash),
          Variable<String>(now),
          Variable<String>(cashDrawerSessionId),
        ],
      );
    }

    await _writeAuditLogInTransaction(
      _db,
      action: 'create_fixed_asset',
      entityType: 'fixed_asset',
      entityId: assetId,
      referenceType: 'fixed_asset',
      referenceId: assetId,
      details: paidFromCashDrawer
          ? '$normalizedCode - $normalizedName - cash drawer purchase'
          : '$normalizedCode - $normalizedName',
      createdBy: createdBy,
      storeId: storeId,
      branchId: branchId,
      createdAt: now,
    );
  });

  _notifyMutation();
}

Future<bool> reverseFixedAssetAcquisition({
  required String assetId,
  required String reason,
  String createdBy = '',
  String createdByUserId = '',
  String deviceId = '',
}) async {
  if (!isAvailable) return false;
  final cleanAssetId = assetId.trim();
  final cleanReason = reason.trim();
  if (cleanAssetId.isEmpty || cleanReason.isEmpty) {
    throw ArgumentError('An asset and reversal reason are required.');
  }
  final nowDate = DateTime.now().toUtc();
  final now = nowDate.toIso8601String();
  var didReverse = false;

  await _db.transaction(() async {
    final asset = await _db.customSelect(
      '''
        SELECT id, status, store_id, branch_id
        FROM fixed_assets
        WHERE id = ? AND deleted_at = ''
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(cleanAssetId)],
    ).getSingleOrNull();
    if (asset == null) throw StateError('Fixed asset does not exist.');

    final original = await _db.customSelect(
      '''
        SELECT id, status FROM journal_entries
        WHERE reference_type = 'fixed_asset' AND reference_id = ?
          AND deleted_at = ''
        ORDER BY created_at DESC
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(cleanAssetId)],
    ).getSingleOrNull();
    if (original == null) {
      throw StateError('Fixed asset acquisition journal is missing.');
    }
    final originalEntryId = original.data['id']?.toString() ?? '';
    final reversal = await _db.customSelect(
      '''
        SELECT id FROM journal_entries
        WHERE reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(originalEntryId)],
    ).getSingleOrNull();
    final assetStatus = asset.data['status']?.toString() ?? '';
    if (assetStatus == 'inactive' &&
        original.data['status']?.toString() == 'reversed' &&
        reversal != null) {
      final priorCashOperation = await _db.customSelect(
        '''
          SELECT status FROM cash_operations
          WHERE journal_entry_id = ? AND deleted_at = ''
          LIMIT 1
          ''',
        variables: <Variable<Object>>[Variable<String>(originalEntryId)],
      ).getSingleOrNull();
      if (priorCashOperation == null ||
          priorCashOperation.data['status']?.toString() == 'reversed') {
        return;
      }
      throw StateError('Fixed asset reversal is only partially recorded.');
    }
    if (assetStatus != 'active' ||
        original.data['status']?.toString() != 'posted' ||
        reversal != null) {
      throw StateError('Only an active, unreversed acquisition can be reversed.');
    }

    final depreciation = await _db.customSelect(
      '''
        SELECT id FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = ''
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(cleanAssetId)],
    ).getSingleOrNull();
    if (depreciation != null) {
      throw StateError(
        'Reverse the asset depreciation entries before reversing its acquisition.',
      );
    }

    final branchId = asset.data['branch_id']?.toString() ?? '';
    await _assertDateNotInClosedPeriod(nowDate, branchId, database: _db);
    final cashOperation = await _db.customSelect(
      '''
        SELECT id, status FROM cash_operations
        WHERE journal_entry_id = ? AND deleted_at = ''
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(originalEntryId)],
    ).getSingleOrNull();
    final cashRows = await CashLedgerService(_db).list(
      referenceType: 'fixed_asset',
      referenceId: cleanAssetId,
      limit: 500,
    );
    final originalCashRows = cashRows
        .where((row) => row.reversalOfId.isEmpty)
        .toList(growable: false);
    if (cashOperation == null && originalCashRows.isNotEmpty) {
      throw StateError('Fixed asset cash operation record is missing.');
    }
    if (cashOperation != null) {
      if (cashOperation.data['status']?.toString() != 'posted' ||
          originalCashRows.isEmpty) {
        throw StateError('Fixed asset cash operation is not reversible.');
      }
      final ledger = CashLedgerService(_db);
      for (final cashRow in originalCashRows) {
        await ledger.reverseTransactionInExistingTransaction(
          cashRow,
          reason: cleanReason,
          createdBy: createdBy,
          createdByUserId: createdByUserId,
          deviceId: deviceId,
          occurredAt: nowDate,
        );
      }
    }

    await reverseEntryForReference(
      referenceType: 'fixed_asset',
      referenceId: cleanAssetId,
      reason: cleanReason,
      createdBy: createdBy,
      adjustCashLocationBalance: false,
      notifyChange: false,
      withinExistingTransaction: true,
    );
    final savedReversal = await _db.customSelect(
      '''
        SELECT id FROM journal_entries
        WHERE reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(originalEntryId)],
    ).getSingleOrNull();
    if (savedReversal == null) {
      throw StateError('Fixed asset compensating journal was not persisted.');
    }
    if (cashOperation != null) {
      final updatedOperation = await _db.customUpdate(
        '''
          UPDATE cash_operations
          SET status = 'reversed', reversed_at = ?, reversal_reason = ?,
              reversed_by = ?, reversed_by_user_id = ?, updated_at = ?
          WHERE id = ? AND status = 'posted' AND deleted_at = ''
          ''',
        variables: <Variable<Object>>[
          Variable<String>(now),
          Variable<String>(cleanReason),
          Variable<String>(createdBy.trim()),
          Variable<String>(createdByUserId.trim()),
          Variable<String>(now),
          Variable<String>(cashOperation.data['id'].toString()),
        ],
      );
      if (updatedOperation != 1) {
        throw StateError('Fixed asset cash operation changed during reversal.');
      }
    }
    final updatedAsset = await _db.customUpdate(
      '''
        UPDATE fixed_assets SET status = 'inactive', updated_at = ?
        WHERE id = ? AND status = 'active' AND deleted_at = ''
        ''',
      variables: <Variable<Object>>[
        Variable<String>(now),
        Variable<String>(cleanAssetId),
      ],
    );
    if (updatedAsset != 1) {
      throw StateError('Fixed asset changed during reversal.');
    }
    await _writeAuditLogInTransaction(
      _db,
      action: 'reverse_fixed_asset_acquisition',
      entityType: 'fixed_asset',
      entityId: cleanAssetId,
      referenceType: 'fixed_asset',
      referenceId: cleanAssetId,
      details: cleanReason,
      createdBy: createdBy,
      storeId: asset.data['store_id']?.toString() ?? '',
      branchId: branchId,
      createdAt: now,
    );
    didReverse = true;
  });
  if (didReverse) _notifyMutation();
  return didReverse;
}

Future<int> runDepreciationForAsset({
  required String assetId,
  DateTime? throughDate,
  String createdBy = '',
}) async {
  if (!isAvailable) return 0;
  final row = await _db.customSelect(
    '''
      SELECT *
      FROM fixed_assets
      WHERE id = ? AND deleted_at = '' AND status = 'active'
      LIMIT 1
      ''',
    variables: <Variable<Object>>[Variable<String>(assetId)],
  ).getSingleOrNull();
  if (row == null) throw ArgumentError('الأصل الثابت غير موجود: $assetId');
  final posted = await _runDepreciationForAssetRow(row.data,
      throughDate: throughDate, createdBy: createdBy);
  if (posted > 0) _notifyMutation();
  return posted;
}

Future<int> reverseAssetDepreciation({
  required String assetId,
  required String reason,
  String createdBy = '',
}) async {
  if (!isAvailable) return 0;
  final cleanAssetId = assetId.trim();
  final cleanReason = reason.trim();
  if (cleanAssetId.isEmpty || cleanReason.isEmpty) {
    throw ArgumentError('An asset and reversal reason are required.');
  }
  final nowDate = DateTime.now().toUtc();
  final now = nowDate.toIso8601String();
  var reversedCount = 0;
  await _db.transaction(() async {
    final asset = await _db.customSelect(
      '''
        SELECT id, status, branch_id FROM fixed_assets
        WHERE id = ? AND deleted_at = ''
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(cleanAssetId)],
    ).getSingleOrNull();
    if (asset == null || asset.data['status']?.toString() != 'active') {
      throw StateError('Depreciation can only be reversed for an active asset.');
    }
    final rows = await _db.customSelect(
      '''
        SELECT id, period_key, journal_entry_id, store_id, branch_id
        FROM fixed_asset_depreciation
        WHERE asset_id = ? AND deleted_at = ''
        ORDER BY period_key, id
        ''',
      variables: <Variable<Object>>[Variable<String>(cleanAssetId)],
    ).get();
    if (rows.isEmpty) return;
    final branchId = asset.data['branch_id']?.toString() ?? '';
    await _assertDateNotInClosedPeriod(nowDate, branchId, database: _db);

    final sourceEntryIds = <String>[];
    for (final row in rows) {
      final depreciationId = row.data['id']?.toString() ?? '';
      final entryId = row.data['journal_entry_id']?.toString() ?? '';
      if (depreciationId.isEmpty || entryId.isEmpty) {
        throw StateError('Depreciation schedule is missing its journal link.');
      }
      final entry = await _db.customSelect(
        '''
          SELECT id FROM journal_entries
          WHERE id = ? AND reference_type = 'fixed_asset_depreciation'
            AND reference_id = ? AND status = 'posted' AND deleted_at = ''
          LIMIT 1
          ''',
        variables: <Variable<Object>>[
          Variable<String>(entryId),
          Variable<String>(depreciationId),
        ],
      ).getSingleOrNull();
      final existingReversal = await _db.customSelect(
        '''
          SELECT id FROM journal_entries
          WHERE reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''
          LIMIT 1
          ''',
        variables: <Variable<Object>>[Variable<String>(entryId)],
      ).getSingleOrNull();
      if (entry == null || existingReversal != null) {
        throw StateError(
          'Depreciation journal history does not match its active schedule.',
        );
      }
      sourceEntryIds.add(entryId);
    }

    for (var index = 0; index < rows.length; index += 1) {
      final row = rows[index].data;
      final depreciationId = row['id']?.toString() ?? '';
      await reverseEntryForReference(
        referenceType: 'fixed_asset_depreciation',
        referenceId: depreciationId,
        reason: cleanReason,
        createdBy: createdBy,
        adjustCashLocationBalance: false,
        notifyChange: false,
        withinExistingTransaction: true,
      );
      final reversal = await _db.customSelect(
        '''
          SELECT id FROM journal_entries
          WHERE reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''
          LIMIT 1
          ''',
        variables: <Variable<Object>>[
          Variable<String>(sourceEntryIds[index]),
        ],
      ).getSingleOrNull();
      if (reversal == null) {
        throw StateError('Depreciation compensating journal was not persisted.');
      }
      final updated = await _db.customUpdate(
        '''
          UPDATE fixed_asset_depreciation SET deleted_at = ?
          WHERE id = ? AND asset_id = ? AND deleted_at = ''
          ''',
        variables: <Variable<Object>>[
          Variable<String>(now),
          Variable<String>(depreciationId),
          Variable<String>(cleanAssetId),
        ],
      );
      if (updated != 1) {
        throw StateError('Depreciation schedule changed during reversal.');
      }
      await _writeAuditLogInTransaction(
        _db,
        action: 'reverse_fixed_asset_depreciation',
        entityType: 'fixed_asset_depreciation',
        entityId: depreciationId,
        referenceType: 'fixed_asset',
        referenceId: cleanAssetId,
        details: '${row['period_key']}: $cleanReason',
        createdBy: createdBy,
        storeId: row['store_id']?.toString() ?? '',
        branchId: row['branch_id']?.toString() ?? branchId,
        createdAt: now,
      );
      reversedCount++;
    }
  });
  if (reversedCount > 0) _notifyMutation();
  return reversedCount;
}

Future<int> runDepreciationForAllAssets({
  DateTime? throughDate,
  String createdBy = '',
}) async {
  if (!isAvailable) return 0;
  final rows = await _db.customSelect(
    '''
      SELECT *
      FROM fixed_assets
      WHERE deleted_at = '' AND status = 'active' AND useful_life_months > 0 AND purchase_value > 0
      ORDER BY acquisition_date, code
      ''',
  ).get();
  var posted = 0;
  for (final row in rows) {
    posted += await _runDepreciationForAssetRow(row.data,
        throughDate: throughDate, createdBy: createdBy);
  }
  if (posted > 0) _notifyMutation();
  return posted;
}

Future<int> _runDepreciationForAssetRow(
  Map<String, Object?> asset, {
  DateTime? throughDate,
  String createdBy = '',
}) async {
  final id = asset['id']?.toString() ?? '';
  final code = asset['code']?.toString() ?? '';
  final name = asset['name']?.toString() ?? '';
  final purchaseValue = _roundMoney(_num(asset['purchase_value']));
  final usefulLifeMonths = (asset['useful_life_months'] as int?) ??
      int.tryParse(asset['useful_life_months']?.toString() ?? '') ??
      0;
  final acquisitionDate =
      DateTime.tryParse(asset['acquisition_date']?.toString() ?? '')?.toLocal();
  if (id.isEmpty ||
      acquisitionDate == null ||
      purchaseValue <= 0 ||
      usefulLifeMonths <= 0) {
    return 0;
  }

  final end = throughDate ?? DateTime.now();
  final endMonth = DateTime(end.year, end.month, 1);
  final firstMonth = DateTime(acquisitionDate.year, acquisitionDate.month, 1);
  var elapsedMonths = ((endMonth.year - firstMonth.year) * 12) +
      (endMonth.month - firstMonth.month) +
      1;
  if (elapsedMonths < 1) return 0;
  if (elapsedMonths > usefulLifeMonths) elapsedMonths = usefulLifeMonths;

  final existingRows = await _db.customSelect(
    '''
      SELECT period_key, COALESCE(SUM(amount), 0) AS amount
      FROM fixed_asset_depreciation
      WHERE asset_id = ? AND deleted_at = ''
      GROUP BY period_key
      ''',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).get();
  final existing = <String, double>{
    for (final row in existingRows)
      row.data['period_key'].toString(): _num(row.data['amount']),
  };
  final accumulatedBefore =
      existing.values.fold<double>(0, (sum, amount) => sum + amount);
  var accumulated = _roundMoney(accumulatedBefore);
  var posted = 0;
  final monthly = _roundMoney(purchaseValue / usefulLifeMonths);
  final accounts = await readDefaultAccountMap();
  final expenseAccount =
      _requiredAccount(accounts, 'default_depreciation_expense_account_id');
  final accumulatedAccount =
      _requiredAccount(accounts, 'default_accumulated_depreciation_account_id');
  await _accountSnapshot(_db, expenseAccount);
  await _accountSnapshot(_db, accumulatedAccount);

  for (var i = 0; i < elapsedMonths; i++) {
    final period = DateTime(firstMonth.year, firstMonth.month + i, 1);
    final periodKey =
        '${period.year.toString().padLeft(4, '0')}-${period.month.toString().padLeft(2, '0')}';
    if (existing.containsKey(periodKey)) continue;
    final remaining = _roundMoney(purchaseValue - accumulated);
    if (remaining <= 0) break;
    final amount = _roundMoney(
        remaining < monthly || i == usefulLifeMonths - 1 ? remaining : monthly);
    if (amount <= 0) continue;
    final depreciationId = _newId('dep');
    final depreciationDate =
        DateTime(period.year, period.month + 1, 0, 23, 59, 59);
    final nextAccumulated = _roundMoney(accumulated + amount);
    final inserted = await _db.transaction(() async {
      final duplicate = await _db.customSelect(
        '''
          SELECT id
          FROM fixed_asset_depreciation
          WHERE asset_id = ? AND period_key = ? AND deleted_at = ''
          LIMIT 1
          ''',
        variables: <Variable<Object>>[
          Variable<String>(id),
          Variable<String>(periodKey),
        ],
      ).getSingleOrNull();
      if (duplicate != null) return false;

      final entryId = await createPostedEntry(
        JournalEntryDraft(
          entryDate: depreciationDate,
          referenceType: 'fixed_asset_depreciation',
          referenceId: depreciationId,
          referenceNo: '$code-$periodKey',
          description: 'إهلاك الأصل الثابت $code - $name ($periodKey)',
          createdBy: createdBy,
          storeId: asset['store_id']?.toString() ?? '',
          branchId: asset['branch_id']?.toString() ?? '',
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: expenseAccount,
              debit: amount,
              credit: 0,
              memo: 'مصروف إهلاك $code ($periodKey)',
            ),
            JournalLineDraft(
              accountId: accumulatedAccount,
              debit: 0,
              credit: amount,
              memo: 'مجمع إهلاك $code ($periodKey)',
            ),
          ],
        ),
        database: _db,
        withinExistingTransaction: true,
      );
      if (entryId.isEmpty) {
        throw StateError(
            'Fixed asset depreciation journal entry was not persisted.');
      }
      await _db.customInsert(
        '''
          INSERT INTO fixed_asset_depreciation
            (id, asset_id, period_key, depreciation_date, amount, accumulated_after, book_value_after,
             journal_entry_id, notes, created_at, store_id, branch_id)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
        variables: <Variable<Object>>[
          Variable<String>(depreciationId),
          Variable<String>(id),
          Variable<String>(periodKey),
          Variable<String>(depreciationDate.toUtc().toIso8601String()),
          Variable<double>(amount),
          Variable<double>(nextAccumulated),
          Variable<double>(_roundMoney(purchaseValue - nextAccumulated)),
          Variable<String>(entryId),
          Variable<String>('إهلاك القسط الثابت'),
          Variable<String>(DateTime.now().toUtc().toIso8601String()),
          Variable<String>(asset['store_id']?.toString() ?? ''),
          Variable<String>(asset['branch_id']?.toString() ?? ''),
        ],
      );
      return true;
    });
    if (inserted) {
      accumulated = nextAccumulated;
      posted++;
    }
  }
  return posted;
}
