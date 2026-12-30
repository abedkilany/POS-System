part of 'accounting_service_impl.dart';

Future<void> createCashLocation({
  required String name,
  required String type,
  String code = '',
  String accountId = '',
  String paymentAccountId = '',
  bool isDefault = false,
  String notes = '',
  String storeId = '',
  String branchId = '',
  String deviceId = '',
  String createdBy = '',
}) async {
  if (!isAvailable) return;
  final db = _db;
  final normalizedName = name.trim();
  if (normalizedName.isEmpty) throw ArgumentError('اسم موقع النقدية مطلوب.');
  final normalizedType = _normalizeCashLocationType(type);
  final now = DateTime.now().toUtc().toIso8601String();
  final locationId = _newId('cashloc');
  final normalizedCode = code.trim().isEmpty
      ? 'CASH-${DateTime.now().microsecondsSinceEpoch}'
      : code.trim().toUpperCase();
  var created = false;
  await db.transaction(() async {
    final existing = await db.customSelect(
      '''
        SELECT id, name, type, account_id, payment_account_id, is_default,
               notes, store_id, branch_id, device_id
        FROM cash_locations
        WHERE code = ? AND deleted_at = ''
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(normalizedCode)],
    ).getSingleOrNull();
    if (existing != null) {
      final row = existing.data;
      final sameRequest =
          row['name']?.toString() == normalizedName &&
          row['type']?.toString() == normalizedType &&
          (accountId.trim().isEmpty ||
              row['account_id']?.toString() == accountId.trim()) &&
          row['payment_account_id']?.toString() == paymentAccountId.trim() &&
          (row['is_default'] as int? ?? 0) == (isDefault ? 1 : 0) &&
          row['notes']?.toString() == notes.trim() &&
          row['store_id']?.toString() == storeId &&
          row['branch_id']?.toString() == branchId &&
          row['device_id']?.toString() == deviceId.trim();
      if (!sameRequest) {
        throw StateError('Cash location code is already in use.');
      }
      return;
    }
    final resolvedAccountId = accountId.trim().isEmpty
        ? await _createCashLocationAccount(
            locationId: locationId,
            name: normalizedName,
            type: normalizedType,
            code: normalizedCode,
            storeId: storeId,
            branchId: branchId,
          )
        : accountId.trim();
    await _accountSnapshot(db, resolvedAccountId);
    if (isDefault) {
      await db.customUpdate(
        "UPDATE cash_locations SET is_default = 0, updated_at = ? WHERE type = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(now),
          Variable<String>(normalizedType)
        ],
      );
    }
    await db.customInsert(
      '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, parent_id, payment_account_id, is_default, is_active,
           allow_negative, current_balance, notes, created_at, updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, 0, ?, ?, ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        Variable<String>(locationId),
        Variable<String>(normalizedCode),
        Variable<String>(normalizedName),
        Variable<String>(normalizedType),
        Variable<String>(resolvedAccountId),
        Variable<String>(''),
        Variable<String>(paymentAccountId.trim()),
        Variable<int>(isDefault ? 1 : 0),
        Variable<int>(0),
        Variable<String>(notes.trim()),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(storeId),
        Variable<String>(branchId),
        Variable<String>(deviceId.trim()),
      ],
    );
    await _writeAuditLogInTransaction(
      db,
      action: 'create_cash_location',
      entityType: 'cash_location',
      entityId: locationId,
      details: normalizedName,
      createdBy: createdBy,
      storeId: storeId,
      branchId: branchId,
      createdAt: now,
    );
    created = true;
  });
  if (created) _notifyMutation();
}

Future<void> linkCashDrawerToDevice({
  required String cashLocationId,
  required String deviceId,
  String branchId = '',
}) async {
  if (!isAvailable) return;
  final cleanLocationId = cashLocationId.trim();
  final cleanDeviceId = deviceId.trim();
  final cleanBranchId = branchId.trim();
  if (cleanLocationId.isEmpty) {
    throw ArgumentError('درج النقدية مطلوب.');
  }
  if (cleanDeviceId.isEmpty) {
    throw ArgumentError('معرّف الجهاز مطلوب.');
  }
  final now = DateTime.now().toUtc().toIso8601String();
  final row = await _db.customSelect(
    """
      SELECT id, type, name
      FROM cash_locations
      WHERE id = ? AND deleted_at = '' AND is_active = 1
      LIMIT 1
      """,
    variables: <Variable<Object>>[Variable<String>(cleanLocationId)],
  ).getSingleOrNull();
  if (row == null) throw StateError('درج النقدية غير موجود.');
  if ((row.data['type']?.toString() ?? '') != 'cash_drawer') {
    throw StateError('يمكن ربط أدراج النقد فقط بالأجهزة.');
  }
  await _db.transaction(() async {
    await _db.customUpdate(
      """
        UPDATE cash_locations
        SET device_id = '', updated_at = ?
        WHERE device_id = ? AND id <> ? AND type = 'cash_drawer' AND deleted_at = ''
        """,
      variables: <Variable<Object>>[
        Variable<String>(now),
        Variable<String>(cleanDeviceId),
        Variable<String>(cleanLocationId),
      ],
    );
    await _db.customUpdate(
      """
        UPDATE cash_locations
        SET device_id = ?,
            branch_id = CASE WHEN ? <> '' THEN ? ELSE branch_id END,
            updated_at = ?
        WHERE id = ?
        """,
      variables: <Variable<Object>>[
        Variable<String>(cleanDeviceId),
        Variable<String>(cleanBranchId),
        Variable<String>(cleanBranchId),
        Variable<String>(now),
        Variable<String>(cleanLocationId),
      ],
    );
  });
  _notifyMutation();
}

Future<void> unlinkCashDrawerFromDevice({required String deviceId}) async {
  if (!isAvailable) return;
  final cleanDeviceId = deviceId.trim();
  if (cleanDeviceId.isEmpty) return;
  await _db.customUpdate(
    "UPDATE cash_locations SET device_id = '', updated_at = ? WHERE device_id = ? AND type = 'cash_drawer' AND deleted_at = ''",
    variables: <Variable<Object>>[
      Variable<String>(DateTime.now().toUtc().toIso8601String()),
      Variable<String>(cleanDeviceId),
    ],
  );
  _notifyMutation();
}

Future<String> createCashTransfer({
  required BusinessSessionContext authorization,
  required String fromLocationId,
  required String toLocationId,
  required double amount,
  DateTime? transferDate,
  String notes = '',
  String createdBy = '',
  String createdByUserId = '',
  String storeId = '',
  String branchId = '',
  String deviceId = '',
  String fromSessionId = '',
  String toSessionId = '',
  String transferKind = 'vault_transfer',
  String idempotencyKey = '',
  bool notifyChange = true,
  bool withinExistingTransaction = false,
}) async {
  authorization.requirePermission(AppPermission.cashBoxManage);
  if (!isAvailable) return '';
  final cleanAmount = _roundMoney(amount);
  if (cleanAmount <= 0) {
    throw ArgumentError('مبلغ التحويل يجب أن يكون أكبر من صفر.');
  }
  final normalizedKind = transferKind.trim() == 'shift_transfer'
      ? 'shift_transfer'
      : 'vault_transfer';
  final cleanKey = idempotencyKey.trim();
  if (cleanKey.isNotEmpty) {
    final existing = await _db.customSelect(
      "SELECT id FROM cash_transfers WHERE idempotency_key = ? AND deleted_at = '' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(cleanKey)],
    ).getSingleOrNull();
    if (existing != null) return existing.data['id']?.toString() ?? '';
  }

  final fromLocation = await _cashLocationSnapshot(fromLocationId);
  final toLocation = await _cashLocationSnapshot(toLocationId);
  if (fromLocation.id == toLocation.id) {
    throw ArgumentError('لا يمكن التحويل إلى نفس موقع النقدية.');
  }

  if (normalizedKind == 'shift_transfer') {
    final cleanFromSessionId = fromSessionId.trim();
    final cleanToSessionId = toSessionId.trim();
    if (fromLocation.type != 'cash_drawer' ||
        toLocation.type != 'cash_drawer') {
      throw StateError('تحويل الوردية يجب أن يكون بين درجَي نقدية.');
    }
    if (cleanFromSessionId.isEmpty || cleanToSessionId.isEmpty) {
      throw StateError('تحويل الوردية يتطلب وردية مفتوحة للمصدر والوجهة.');
    }
    final sessions = await _db.customSelect(
      '''
        SELECT id, cash_location_id
        FROM cash_drawer_sessions
        WHERE id IN (?, ?) AND status = 'open'
        ''',
      variables: <Variable<Object>>[
        Variable<String>(cleanFromSessionId),
        Variable<String>(cleanToSessionId),
      ],
    ).get();
    final openById = <String, String>{
      for (final row in sessions)
        row.data['id']?.toString() ?? '':
            row.data['cash_location_id']?.toString() ?? '',
    };
    if (openById[cleanFromSessionId] != fromLocation.id ||
        openById[cleanToSessionId] != toLocation.id) {
      throw StateError(
          'تحويل الوردية يتطلب ورديتين مفتوحتين ومطابقتين لدرجَي المصدر والوجهة.');
    }
  }
  await ensureCashOutflowAllowed(
    cashLocationId: fromLocation.id,
    amount: cleanAmount,
    database: _db,
  );

  final id = _newId('cashtx');
  final date = transferDate ?? DateTime.now();
  final nowDate = DateTime.now().toUtc();
  final now = nowDate.toIso8601String();
  final transferNo = await _nextCashTransferNo(date);
  final ledger = CashLedgerService(_db);
  String entryId = '';

  Future<void> persistTransfer() async {
    entryId = await createPostedEntry(
      JournalEntryDraft(
        entryDate: date,
        referenceType: 'cash_transfer',
        referenceId: id,
        referenceNo: transferNo,
        description:
            'تحويل نقدية من ${fromLocation.name} إلى ${toLocation.name}',
        source: 'system',
        createdBy: createdBy,
        storeId: storeId,
        branchId: branchId,
        lines: <JournalLineDraft>[
          JournalLineDraft(
              accountId: toLocation.accountId,
              debit: cleanAmount,
              credit: 0,
              memo: 'استلام تحويل نقدية'),
          JournalLineDraft(
              accountId: fromLocation.accountId,
              debit: 0,
              credit: cleanAmount,
              memo: 'إرسال تحويل نقدية'),
        ],
      ),
      database: _db,
      withinExistingTransaction: true,
    );
    if (entryId.isEmpty) {
      throw StateError('تعذر إنشاء القيد المحاسبي لتحويل النقدية.');
    }

    await _db.customInsert(
      '''
        INSERT INTO cash_transfers
          (id, transfer_no, transfer_date, from_location_id, to_location_id, amount, status, journal_entry_id,
           reference_type, reference_id, notes, created_by, approved_by, created_at, updated_at, store_id, branch_id,
           transfer_kind, from_session_id, to_session_id, created_by_user_id, device_id, idempotency_key)
        VALUES (?, ?, ?, ?, ?, ?, 'posted', ?, 'cash_transfer', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        Variable<String>(id),
        Variable<String>(transferNo),
        Variable<String>(date.toUtc().toIso8601String()),
        Variable<String>(fromLocation.id),
        Variable<String>(toLocation.id),
        Variable<double>(cleanAmount),
        Variable<String>(entryId),
        Variable<String>(id),
        Variable<String>(notes.trim()),
        Variable<String>(createdBy),
        Variable<String>(createdBy),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(storeId),
        Variable<String>(branchId),
        Variable<String>(normalizedKind),
        Variable<String>(fromSessionId.trim()),
        Variable<String>(toSessionId.trim()),
        Variable<String>(createdByUserId.trim()),
        Variable<String>(deviceId.trim()),
        Variable<String>(cleanKey),
      ],
    );

    await ledger.appendInExistingTransaction(CashLedgerTransaction(
      id: '${id}_out',
      type: normalizedKind,
      direction: 'out',
      amount: cleanAmount,
      cashLocationId: fromLocation.id,
      cashDrawerSessionId: fromSessionId.trim(),
      referenceType: 'cash_transfer',
      referenceId: id,
      referenceNumber: transferNo,
      paymentMethod: 'Cash',
      createdBy: createdBy.trim(),
      createdByUserId: createdByUserId.trim(),
      deviceId: deviceId.trim(),
      branchId: branchId.trim(),
      storeId: storeId.trim(),
      notes: notes.trim(),
      idempotencyKey: cleanKey.isEmpty ? '' : '$cleanKey:out',
      occurredAt: date.toUtc(),
      createdAt: nowDate,
      updatedAt: nowDate,
      lastModifiedByDeviceId: deviceId.trim(),
    ));
    await ledger.appendInExistingTransaction(CashLedgerTransaction(
      id: '${id}_in',
      type: normalizedKind,
      direction: 'in',
      amount: cleanAmount,
      cashLocationId: toLocation.id,
      cashDrawerSessionId: toSessionId.trim(),
      referenceType: 'cash_transfer',
      referenceId: id,
      referenceNumber: transferNo,
      paymentMethod: 'Cash',
      createdBy: createdBy.trim(),
      createdByUserId: createdByUserId.trim(),
      deviceId: deviceId.trim(),
      branchId: branchId.trim(),
      storeId: storeId.trim(),
      notes: notes.trim(),
      idempotencyKey: cleanKey.isEmpty ? '' : '$cleanKey:in',
      occurredAt: date.toUtc(),
      createdAt: nowDate,
      updatedAt: nowDate,
      lastModifiedByDeviceId: deviceId.trim(),
    ));

    await applyCashLocationDelta(
      cashLocationId: fromLocation.id,
      delta: -cleanAmount,
      updatedAt: now,
      database: _db,
    );
    await applyCashLocationDelta(
      cashLocationId: toLocation.id,
      delta: cleanAmount,
      updatedAt: now,
      database: _db,
    );
  }

  if (withinExistingTransaction) {
    await persistTransfer();
  } else {
    await _db.transaction(persistTransfer);
  }
  if (notifyChange) _notifyMutation();
  await _writeAuditLog(
    action: normalizedKind == 'shift_transfer'
        ? 'create_shift_transfer'
        : 'create_vault_transfer',
    entityType: 'cash_transfer',
    entityId: id,
    details:
        '$transferNo: ${fromLocation.name} -> ${toLocation.name}: $cleanAmount',
    createdBy: createdBy,
    storeId: storeId,
    branchId: branchId,
  );
  return id;
}

Future<void> createPaymentAccount({
  required String name,
  required String type,
  required String accountId,
  String requestId = '',
  bool isDefault = false,
  String notes = '',
  String storeId = '',
  String branchId = '',
}) async {
  if (!isAvailable) return;
  final db = _db;
  final normalizedName = name.trim().isEmpty ? type.trim() : name.trim();
  final normalizedType = type.trim().isEmpty ? 'other' : type.trim();
  final normalizedAccountId = accountId.trim();
  final normalizedRequestId = requestId.trim();
  final paymentAccountId = normalizedRequestId.isEmpty
      ? _newId('payacc')
      : 'payacc_$normalizedRequestId';
  final originalDefaultKey = 'payment_account_create_default_v1:$paymentAccountId';
  final now = DateTime.now().toUtc().toIso8601String();
  var created = false;
  await db.transaction(() async {
    final existing = await db.customSelect(
      '''
        SELECT name, type, account_id, notes, store_id, branch_id
        FROM payment_accounts
        WHERE id = ?
        LIMIT 1
        ''',
      variables: <Variable<Object>>[Variable<String>(paymentAccountId)],
    ).getSingleOrNull();
    if (existing != null) {
      final row = existing.data;
      final originalDefault = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: [Variable<String>(originalDefaultKey)],
      ).getSingleOrNull();
      final sameOriginalDefault = originalDefault == null ||
          originalDefault.read<String>('value') == (isDefault ? '1' : '0');
      final sameRequest = sameOriginalDefault &&
          row['name']?.toString() == normalizedName &&
          row['type']?.toString() == normalizedType &&
          row['account_id']?.toString() == normalizedAccountId &&
          row['notes']?.toString() == notes &&
          row['store_id']?.toString() == storeId &&
          row['branch_id']?.toString() == branchId;
      if (!sameRequest) {
        throw StateError('Payment account request identity is already in use.');
      }
      // is_default is mutable: an earlier create may have been superseded.
      // Replaying its request must not make that older account default again.
      return;
    }
    await _accountSnapshot(db, normalizedAccountId);
    if (isDefault) {
      await db.customUpdate(
        "UPDATE payment_accounts SET is_default = 0, updated_at = ? WHERE type = ? AND deleted_at = ''",
        variables: <Variable<Object>>[
          Variable<String>(now),
          Variable<String>(normalizedType)
        ],
      );
    }
    await db.customInsert(
      '''
        INSERT INTO payment_accounts
          (id, name, type, account_id, is_default, is_active, notes, created_at, updated_at, store_id, branch_id)
        VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        Variable<String>(paymentAccountId),
        Variable<String>(normalizedName),
        Variable<String>(normalizedType),
        Variable<String>(normalizedAccountId),
        Variable<int>(isDefault ? 1 : 0),
        Variable<String>(notes),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(storeId),
        Variable<String>(branchId),
      ],
    );
    if (normalizedRequestId.isNotEmpty) {
      await BusinessSqliteStore.saveKeyJson(
        db,
        originalDefaultKey,
        isDefault ? '1' : '0',
      );
    }
    await _writeAuditLogInTransaction(
      db,
      action: 'create_payment_account',
      entityType: 'payment_account',
      entityId: paymentAccountId,
      details: normalizedName,
      storeId: storeId,
      branchId: branchId,
      createdAt: now,
    );
    created = true;
  });
  if (created) _notifyMutation();
}

Future<void> createCheque({
  required String chequeNo,
  required String direction,
  required String partyType,
  required String partyId,
  required String partyName,
  required String bankName,
  required DateTime dueDate,
  required double amount,
  String notes = '',
  String storeId = '',
  String branchId = '',
}) async {
  if (!isAvailable) return;
  if (_cleanAmount(amount) <= 0) throw ArgumentError('قيمة الشيك مطلوبة.');
  final now = DateTime.now().toUtc().toIso8601String();
  final chequeId = _newId('chq');
  final db = _db;
  await db.transaction(() async {
    await db.customInsert(
      '''
        INSERT INTO cheques
          (id, cheque_no, direction, party_type, party_id, party_name, bank_name, due_date,
           amount, status, notes, created_at, updated_at, store_id, branch_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?)
        ''',
      variables: <Variable<Object>>[
        Variable<String>(chequeId),
        Variable<String>(chequeNo.trim()),
        Variable<String>(direction == 'issued' ? 'issued' : 'received'),
        Variable<String>(partyType),
        Variable<String>(partyId),
        Variable<String>(partyName),
        Variable<String>(bankName),
        Variable<String>(dueDate.toUtc().toIso8601String()),
        Variable<double>(_roundMoney(amount)),
        Variable<String>(notes),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(storeId),
        Variable<String>(branchId),
      ],
    );
    await _writeAuditLogInTransaction(db,
        action: 'create_cheque',
        entityType: 'cheque',
        entityId: chequeId,
        details: chequeNo,
        storeId: storeId,
        branchId: branchId,
        createdAt: now,
      );
  });
  _notifyMutation();
}

/// Creates a new presentation linked to the bounced presentation's audit record.
Future<String> representBouncedCheque({
  required BusinessSessionContext authorization,
  required String chequeId,
  required DateTime dueDate,
}) async {
  authorization.requirePermission(AppPermission.accountingManage);
  if (!isAvailable) throw StateError('Accounting database is unavailable.');
  final identity = authorization.appIdentity;
  final actor = authorization.activeUser;
  if (actor == null || identity.storeId.isEmpty) {
    throw StateError('Cheque re-presentation requires a signed-in company actor.');
  }
  final db = _db;
  final id = await db.transaction(() async {
    final cheque = await db.customSelect(
      "SELECT cheque_no FROM cheques WHERE id = ? AND status = 'bounced' "
      'AND store_id = ? AND branch_id = ?',
      variables: [
        Variable(chequeId),
        Variable(identity.storeId),
        Variable(identity.branchId),
      ],
    ).getSingleOrNull();
    if (cheque == null) throw StateError('Select a bounced cheque in this branch.');
    await _assertDateNotInClosedPeriod(
      DateTime.now(), identity.branchId, database: db,
    );
    final existing = await db.customSelect(
      "SELECT entity_id FROM accounting_audit_log WHERE action = 'represent_cheque' "
      "AND reference_type = 'cheque' AND reference_id = ? AND store_id = ?",
      variables: [Variable(chequeId), Variable(identity.storeId)],
    ).getSingleOrNull();
    if (existing != null) {
      throw StateError('A new presentation already exists for this bounced cheque.');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final newId = _newId('chq');
    // The existing cheque workflow posts no journal until a separate financial
    // operation occurs. Re-presentation creates only a pending cheque.
    final inserted = await db.customInsert(
      '''
      INSERT INTO cheques
        (id, cheque_no, direction, party_type, party_id, party_name, bank_name,
         due_date, amount, status, created_at, updated_at, store_id, branch_id)
      SELECT ?, cheque_no, direction, party_type, party_id, party_name, bank_name,
             ?, amount, 'pending', ?, ?, store_id, branch_id
      FROM cheques WHERE id = ? AND status = 'bounced'
      ''',
      variables: [
        Variable(newId),
        Variable(dueDate.toUtc().toIso8601String()),
        Variable(now),
        Variable(now),
        Variable(chequeId),
      ],
    );
    if (inserted <= 0) throw StateError('The new cheque presentation was not recorded.');
    await _writeAuditLogInTransaction(
      db,
      action: 'represent_cheque',
      entityType: 'cheque',
      entityId: newId,
      referenceType: 'cheque',
      referenceId: chequeId,
      details: cheque.read<String>('cheque_no'),
      createdBy: actor.fullName,
      storeId: identity.storeId,
      branchId: identity.branchId,
      createdAt: now,
    );
    return newId;
  });
  _notifyMutation();
  return id;
}

Future<void> settleCheque(
    {required String chequeId, String settledBy = ''}) async {
  if (!isAvailable) return;
  final now = DateTime.now().toUtc().toIso8601String();
  var settled = false;
  await _db.transaction(() async {
    final row = await _db.customSelect(
      "SELECT cheque_no, direction, party_type, party_id, party_name, amount, store_id, branch_id "
      "FROM cheques WHERE id = ? AND status = 'pending' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingleOrNull();
    if (row == null) return;

    final direction = row.data['direction']?.toString() ?? '';
    if (direction != 'received' && direction != 'issued') {
      throw StateError('Cheque direction is invalid.');
    }
    final bankAccountId = await _requireExplicitChequeAccount(_db, 'bank');
    final counterpartyAccountId = await _requireExplicitChequeAccount(
      _db,
      direction == 'received' ? 'accounts_receivable' : 'accounts_payable',
    );
    if (bankAccountId == counterpartyAccountId) {
      throw StateError('Cheque settlement requires two distinct configured accounts.');
    }
    final amount = _roundMoney(_num(row.data['amount']));
    if (amount <= 0) throw StateError('Cheque amount must be greater than zero.');
    final storeId = row.data['store_id']?.toString() ?? '';
    final branchId = row.data['branch_id']?.toString() ?? '';
    final chequeNo = row.data['cheque_no']?.toString() ?? '';
    final partyType = row.data['party_type']?.toString() ?? '';
    final partyId = row.data['party_id']?.toString() ?? '';
    final partyName = row.data['party_name']?.toString() ?? '';
    final entryDate = DateTime.now().toUtc();
    await _assertDateNotInClosedPeriod(entryDate, branchId, database: _db);
    final settlementEntryId = await createPostedEntry(
      JournalEntryDraft(
        entryDate: entryDate,
        referenceType: 'cheque_settlement',
        referenceId: chequeId,
        referenceNo: chequeNo,
        description: direction == 'received'
            ? 'Clear received cheque $chequeNo'
            : 'Clear issued cheque $chequeNo',
        source: 'system',
        createdBy: settledBy,
        storeId: storeId,
        branchId: branchId,
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: direction == 'received'
                ? bankAccountId
                : counterpartyAccountId,
            debit: amount,
            credit: 0,
            memo: 'Cheque settlement $chequeNo',
            partyType: partyType,
            partyId: partyId,
            partyName: partyName,
          ),
          JournalLineDraft(
            accountId: direction == 'received'
                ? counterpartyAccountId
                : bankAccountId,
            debit: 0,
            credit: amount,
            memo: 'Cheque settlement $chequeNo',
            partyType: partyType,
            partyId: partyId,
            partyName: partyName,
          ),
        ],
      ),
      database: _db,
      withinExistingTransaction: true,
    );
    if (settlementEntryId.isEmpty) {
      throw StateError('Cheque settlement already has a journal entry.');
    }
    final updated = await _db.customUpdate(
      "UPDATE cheques SET status = 'cleared', settlement_entry_id = ?, updated_at = ? "
      "WHERE id = ? AND status = 'pending'",
      variables: <Variable<Object>>[
        Variable<String>(settlementEntryId),
        Variable<String>(now),
        Variable<String>(chequeId)
      ],
    );
    if (updated == 0) {
      throw StateError('Cheque settlement status changed during posting.');
    }
    await _writeAuditLogInTransaction(
      _db,
      action: 'clear_cheque',
      entityType: 'cheque',
      entityId: chequeId,
      details: row.data['cheque_no']?.toString() ?? '',
      createdBy: settledBy,
      storeId: row.data['store_id']?.toString() ?? '',
      branchId: row.data['branch_id']?.toString() ?? '',
      createdAt: now,
    );
    settled = true;
  });
  if (!settled) return;
  _notifyMutation();
}

Future<String> _requireExplicitChequeAccount(
  VentioDriftDatabase database,
  String roleKey,
) async {
  final setting = await database.customSelect(
    'SELECT account_id FROM accounting_settings WHERE key = ? LIMIT 1',
    variables: <Variable<Object>>[
      Variable<String>('role_${roleKey}_account_id'),
    ],
  ).getSingleOrNull();
  final accountId = setting?.data['account_id']?.toString().trim() ?? '';
  if (accountId.isEmpty) {
    throw StateError(
      'Select an active postable account for the $roleKey role in Accounting Roles before clearing this cheque.',
    );
  }
  final account = await _accountSnapshot(database, accountId);
  if (!account.isActive || !account.isPostable) {
    throw StateError(
      'The configured $roleKey cheque settlement account is inactive or not postable.',
    );
  }
  return account.id;
}

Future<void> reverseChequeSettlement({
  required String chequeId,
  String reason = '',
  String actor = '',
}) async {
  if (!isAvailable) return;
  var reversed = false;
  final db = _db;
  await db.transaction(() async {
    final cheque = await db.customSelect(
      "SELECT settlement_entry_id, store_id, branch_id FROM cheques "
      "WHERE id = ? AND status = 'cleared' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingleOrNull();
    if (cheque == null) return;
    final settlementEntryId =
        cheque.data['settlement_entry_id']?.toString().trim() ?? '';
    // Historical cleared cheques have no settlement link; leave them alone.
    if (settlementEntryId.isEmpty) return;
    final branchId = cheque.data['branch_id']?.toString() ?? '';
    await _assertDateNotInClosedPeriod(DateTime.now(), branchId, database: db);
    final original = await db.customSelect(
      "SELECT id, entry_no, created_by, store_id, branch_id "
      "FROM journal_entries WHERE id = ? "
      "AND reference_type = 'cheque_settlement' AND reference_id = ? "
      "AND status = 'posted' AND deleted_at = '' LIMIT 1",
      variables: <Variable<Object>>[
        Variable<String>(settlementEntryId),
        Variable<String>(chequeId),
      ],
    ).getSingleOrNull();
    if (original == null) {
      throw StateError('The linked cheque settlement journal is not active.');
    }
    final existingCompensation = await db.customSelect(
      "SELECT id FROM journal_entries WHERE reference_type = 'cheque_settlement_reversal' "
      "AND reference_id = ? AND deleted_at = '' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingleOrNull();
    if (existingCompensation != null) {
      throw StateError('Cheque settlement already has a compensating journal.');
    }
    final originalLines = await db.customSelect(
      'SELECT account_id, debit, credit, memo, party_type, party_id, party_name, cost_center_id '
      'FROM journal_lines WHERE entry_id = ? ORDER BY line_no',
      variables: <Variable<Object>>[Variable<String>(settlementEntryId)],
    ).get();
    if (originalLines.isEmpty) {
      throw StateError('The linked cheque settlement journal has no lines.');
    }
    final now = DateTime.now().toUtc();
    final reversalEntryId = await createPostedEntry(
      JournalEntryDraft(
        entryDate: now,
        referenceType: 'cheque_settlement_reversal',
        referenceId: chequeId,
        referenceNo: original.data['entry_no']?.toString() ?? '',
        description: reason.trim().isEmpty
            ? 'Reverse cheque settlement ${original.data['entry_no'] ?? ''}'
            : 'Reverse cheque settlement: ${reason.trim()}',
        source: 'reversal',
        createdBy: actor.trim().isNotEmpty
            ? actor.trim()
            : (original.data['created_by']?.toString() ?? ''),
        storeId: original.data['store_id']?.toString() ?? '',
        branchId: branchId,
        lines: originalLines.map((line) {
          final data = line.data;
          return JournalLineDraft(
            accountId: data['account_id']?.toString() ?? '',
            debit: _roundMoney(_num(data['credit'])),
            credit: _roundMoney(_num(data['debit'])),
            memo: 'Reversal: ${data['memo']?.toString() ?? ''}',
            partyType: data['party_type']?.toString() ?? '',
            partyId: data['party_id']?.toString() ?? '',
            partyName: data['party_name']?.toString() ?? '',
            costCenterId: data['cost_center_id']?.toString() ?? '',
          );
        }).toList(growable: false),
      ),
      database: db,
      withinExistingTransaction: true,
    );
    if (reversalEntryId.isEmpty) {
      throw StateError('Cheque settlement already has a compensating journal.');
    }
    final linked = await db.customUpdate(
      "UPDATE journal_entries SET reversed_entry_id = ?, updated_at = ? "
      "WHERE id = ? AND status = 'posted' AND reversed_entry_id = ''",
      variables: <Variable<Object>>[
        Variable<String>(settlementEntryId),
        Variable<String>(DateTime.now().toUtc().toIso8601String()),
        Variable<String>(reversalEntryId),
      ],
    );
    if (linked != 1) {
      throw StateError('The compensating journal could not be linked.');
    }
    await _writeAuditLogInTransaction(
      db,
      action: 'reverse_cheque_settlement',
      entityType: 'cheque',
      entityId: chequeId,
      referenceType: 'cheque_settlement',
      referenceId: chequeId,
      details: reason,
      createdBy: actor,
      storeId: cheque.data['store_id']?.toString() ?? '',
      branchId: branchId,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    reversed = true;
  });
  if (reversed) _notifyMutation();
}

Future<void> bounceCheque(
    {required String chequeId, String reason = '', String actor = ''}) async {
  if (!isAvailable) return;
  final now = DateTime.now().toUtc().toIso8601String();
  var bounced = false;
  await _db.transaction(() async {
    final row = await _db.customSelect(
      "SELECT store_id, branch_id FROM cheques WHERE id = ? AND status = 'pending' LIMIT 1",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingleOrNull();
    if (row == null) return;
    final updated = await _db.customUpdate(
      "UPDATE cheques SET status = 'bounced', notes = notes || ?, updated_at = ? WHERE id = ? AND status = 'pending'",
      variables: <Variable<Object>>[
        Variable<String>('\nBounced: $reason'),
        Variable<String>(now),
        Variable<String>(chequeId)
      ],
    );
    if (updated == 0) return;
    await _writeAuditLogInTransaction(
      _db,
      action: 'bounce_cheque',
      entityType: 'cheque',
      entityId: chequeId,
      details: reason,
      createdBy: actor,
      storeId: row.data['store_id']?.toString() ?? '',
      branchId: row.data['branch_id']?.toString() ?? '',
      createdAt: now,
    );
    bounced = true;
  });
  if (!bounced) return;
  _notifyMutation();
}
