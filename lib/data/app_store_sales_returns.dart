part of 'app_store.dart';

typedef _SaleSyncMutation = ({
  String entityType,
  String entityId,
  String operation,
  Map<String, dynamic> payload,
});
typedef _SalePreparedSyncMutation = ({
  SyncChange change,
  SyncQueueItem? queue,
});
typedef _SalePreparedSyncBatch = ({
  int sequenceBefore,
  List<_SalePreparedSyncMutation> events,
});

extension _AppStoreSplitSalesReturns on AppStore {
  Future<_SalePreparedSyncBatch> _stageSaleSyncBatchInTransaction(
    VentioDriftDatabase db,
    List<_SaleSyncMutation> mutations,
  ) async {
    final sequenceBefore = _syncSequence;
    final events = <_SalePreparedSyncMutation>[];
    try {
      for (final mutation in mutations) {
        events.add(_prepareSyncChange(
          entityType: mutation.entityType,
          entityId: mutation.entityId,
          operation: mutation.operation,
          payload: mutation.payload,
        ));
      }
      await SyncSqliteStore.upsertSyncChanges(
        db,
        events.map((event) => event.change).toList(growable: false),
      );
      await SyncSqliteStore.upsertSyncQueueItems(
        db,
        events.map((event) => event.queue).whereType<SyncQueueItem>().toList(),
      );
      await SyncSqliteStore.saveSyncSequence(db, _syncSequence.toString());
      return (sequenceBefore: sequenceBefore, events: events);
    } catch (_) {
      final lastReserved = events.isEmpty ? null : events.last.change.sequence;
      if (lastReserved != null &&
          _syncSequence == lastReserved &&
          lastReserved > sequenceBefore) {
        _syncSequence = sequenceBefore;
      }
      rethrow;
    }
  }

  void _publishSaleSyncBatch(_SalePreparedSyncBatch batch) {
    for (final event in batch.events) {
      _syncChanges.add(event.change);
      if (event.queue != null) _syncQueue.add(event.queue!);
    }
  }

  void _rollbackSaleSyncBatch(_SalePreparedSyncBatch? batch) {
    if (batch == null || batch.events.isEmpty) return;
    final lastReserved = batch.events.last.change.sequence;
    if (_syncSequence == lastReserved && lastReserved > batch.sequenceBefore) {
      _syncSequence = batch.sequenceBefore;
    }
  }

  Future<SaleQuotation> createSaleQuotation({
    required String customerName,
    String customerId = '',
    required List<SaleItem> items,
    double discount = 0,
    String invoiceCurrency = 'USD',
    String note = '',
    DateTime? validUntil,
  }) => _serializeSyncMaintenance(() async {
    requirePermission(AppPermission.quotationsManage);
    if (items.isEmpty) {
      throw ArgumentError('Quotation must contain at least one item.');
    }
    if (!discount.isFinite || discount < 0) {
      throw ArgumentError('Quotation discount must be finite and non-negative.');
    }
    final cleanedDiscount = discount;
    final subtotal = items.fold<double>(0, (sum, item) => sum + item.lineTotal);
    if (!subtotal.isFinite) {
      throw ArgumentError('Quotation subtotal must be finite.');
    }
    if (cleanedDiscount > subtotal) {
      throw ArgumentError('Discount cannot be greater than subtotal.');
    }
    for (final item in items) {
      if (!item.quantity.isFinite ||
          item.quantity <= 0 ||
          !item.unitPrice.isFinite ||
          item.unitPrice < 0 ||
          !item.conversionToBase.isFinite ||
          item.conversionToBase <= 0 ||
          !item.lineTotal.isFinite) {
        throw ArgumentError('Invalid quotation item values.');
      }
      if (_findProductById(item.productId) == null) {
        throw ArgumentError('Product not found: ${item.productName}');
      }
    }
    final now = DateTime.now();
    final normalizedInvoiceCurrency =
        invoiceCurrency.toUpperCase() == 'LBP' ? 'LBP' : 'USD';
    final quotation = SaleQuotation(
      id: now.microsecondsSinceEpoch.toString(),
      quotationNo:
          'QTN-$_invoiceDevicePrefix-${(_saleQuotations.length + 1).toString().padLeft(6, '0')}',
      customerName: customerName.trim().isEmpty
          ? AppStore.walkInCustomerName
          : customerName.trim(),
      customerId: customerId.trim().isEmpty
          ? AppStore.walkInCustomerId
          : customerId.trim(),
      date: now,
      validUntil: validUntil,
      status: 'Draft',
      items: items,
      discount: cleanedDiscount,
      invoiceCurrency: normalizedInvoiceCurrency,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
      deviceId: _deviceId,
      syncStatus: 'pending',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      version: 1,
      lastModifiedByDeviceId: _deviceId,
    );
    final sqliteDb = LocalDatabaseService.isSqliteAuthoritative
        ? SqliteMigrationManager.database
        : null;
    if (sqliteDb != null) {
      await _persistBusinessAndSync(
        sqliteDb,
        entityType: 'sale_quotation',
        entityId: quotation.id,
        operation: 'create',
        payload: quotation.toJson(),
        writeBusiness: () => BusinessSqliteStore.upsertEntityPayloads(
          sqliteDb,
          AppStore._saleQuotationsKey,
          <Map<String, dynamic>>[quotation.toJson()],
        ),
      );
    } else {
      _recordSyncChange(
        entityType: 'sale_quotation',
        entityId: quotation.id,
        operation: 'create',
        payload: quotation.toJson(),
      );
      await _saveDirty(saleQuotations: true, sync: true);
    }
    _saleQuotations.add(quotation);
    notifyListeners();
    return quotation;
  });

  Future<Sale> convertSaleQuotationToSale(
    String quotationId, {
    String paymentMethod = 'Cash',
    String paymentStatus = 'paid',
  }) => _serializeSyncMaintenance(() async {
    _requireAllPermissions(<String>{
      AppPermission.quotationsManage, AppPermission.salesCreate,
    });
    final db = SqliteMigrationManager.database;
    if (db == null || !LocalDatabaseService.isSqliteAuthoritative) {
      throw StateError('Quotation conversion requires authoritative SQLite.');
    }
    final quotation = (await BusinessSqliteStore.readSaleQuotations(db))
        .where((item) => item.id == quotationId).firstOrNull;
    if (quotation == null) throw ArgumentError('Quotation not found.');
    if (quotation.isDeleted) throw StateError('Quotation is deleted.');
    if (quotation.isConverted) throw StateError('Quotation is already converted.');
    await _ensureSyncDataLoaded();
    final invoiceCounterBefore = _invoiceCounter;
    int? sequenceBefore;
    final staged = <({SyncChange change, SyncQueueItem? queue})>[];
    SaleQuotation? updated;
    var committed = false;
    try {
      return await _AppStoreSalesReturnsCreateSale(this).createSale(
        customerName: quotation.customerName,
        customerId: quotation.customerId,
        items: quotation.items,
        discount: quotation.discount,
        originalDiscount: quotation.discount,
        invoiceCurrency: quotation.invoiceCurrency,
        paymentCurrency: quotation.invoiceCurrency,
        paymentMethod: paymentMethod, paymentStatus: paymentStatus,
        beforePostingCommit: (sale) async {
          // The quote linkage, stock, journal, invoice and both outgoing
          // business events commit together, before any optional payment.
          final current = (await BusinessSqliteStore.readSaleQuotations(db))
              .where((item) => item.id == quotationId).firstOrNull;
          if (current == null || current.isDeleted || current.isConverted ||
              current.version != quotation.version) {
            throw StateError('Quotation changed during conversion.');
          }
          final now = DateTime.now();
          final next = current.copyWith(status: 'Converted', convertedSaleId: sale.id,
            updatedAt: now, deviceId: _deviceId, syncStatus: 'pending',
            storeId: appIdentity.storeId, branchId: appIdentity.branchId,
            version: current.version + 1, lastModifiedByDeviceId: _deviceId);
          updated = next;
          await BusinessSqliteStore.upsertEntityPayloads(
            db, AppStore._saleQuotationsKey, [next.toJson()]);
          sequenceBefore = _syncSequence;
          staged.add(_prepareSyncChange(entityType: 'sale', entityId: sale.id,
              operation: 'create', payload: sale.toJson()));
          staged.add(_prepareSyncChange(entityType: 'sale_quotation', entityId: next.id,
              operation: 'convert', payload: next.toJson()));
          for (final event in staged) {
            await SyncSqliteStore.upsertSyncChange(db, event.change);
            if (event.queue != null) {
              await SyncSqliteStore.upsertSyncQueueItem(db, event.queue!);
            }
          }
          await SyncSqliteStore.saveSyncSequence(db, _syncSequence.toString());
        },
        afterPostingCommit: () {
          committed = true;
          final next = updated!;
          final index = _saleQuotations.indexWhere((item) => item.id == quotationId);
          if (index == -1) {
            _saleQuotations.add(next);
          } else {
            _saleQuotations[index] = next;
          }
          for (final event in staged) {
            _syncChanges.add(event.change);
            if (event.queue != null) _syncQueue.add(event.queue!);
          }
        },
      );
    } catch (error) {
      if (!committed) {
        if (_invoiceCounter == invoiceCounterBefore + 1) {
          _invoiceCounter = invoiceCounterBefore;
        }
        if (staged.isNotEmpty && sequenceBefore != null &&
            _syncSequence == staged.last.change.sequence && _syncSequence > 0) {
          _syncSequence = sequenceBefore!;
        }
      }
      if (committed) {
        // Post-commit payment/cache failures must not leave a draft quote
        // or invite a second conversion. Recover the invoice from SQLite.
        await refreshAfterDatabaseChange(AppStore._salesKey);
        notifyListeners();
        throw StateError('Quotation already converted; invoice ${updated!.convertedSaleId} exists. Verify payment and sync before retrying: $error');
      }
      rethrow;
    }
  });

  Future<void> deleteSaleQuotation(String id) async {
    requirePermission(AppPermission.quotationsManage);
    final index = _saleQuotations.indexWhere((item) => item.id == id);
    if (index == -1) return;
    final now = DateTime.now();
    final deleted = _withSyncMeta<SaleQuotation>(
      _saleQuotations[index].copyWith(deletedAt: now, updatedAt: now),
      now,
    );
    _saleQuotations[index] = deleted;
    _recordSyncChange(
      entityType: 'sale_quotation',
      entityId: id,
      operation: 'delete',
      payload: deleted.toJson(),
    );
    await _saveDirty(saleQuotations: true, sync: true);
    notifyListeners();
  }

  DeliveryNote? deliveryNoteForSale(String saleId) {
    _ensureDeliveryNoteLookupCache();
    return _cachedDeliveryNoteBySaleId?[saleId];
  }

  Future<DeliveryNote> createDeliveryNoteFromSale(
    String saleId, {
    String note = '',
  }) async {
    requirePermission(AppPermission.deliveryNotesManage);
    final saleIndex = _sales.indexWhere((item) => item.id == saleId);
    final sale =
        saleIndex == -1 ? await _saleByIdFromSqlite(saleId) : _sales[saleIndex];
    if (sale == null) throw ArgumentError('Sale not found.');
    if (sale.isDeleted) throw StateError('Sale is deleted.');
    if (sale.isCancelled) {
      throw StateError(
        'Cannot create a delivery note for a cancelled or returned sale.',
      );
    }
    final existing = deliveryNoteForSale(saleId);
    if (existing != null) return existing;
    final now = DateTime.now();
    final deliveryNote = DeliveryNote(
      id: '${now.microsecondsSinceEpoch}-delivery',
      deliveryNo:
          'DLV-$_invoiceDevicePrefix-${(_deliveryNotes.where((item) => !item.isDeleted).length + 1).toString().padLeft(6, '0')}',
      saleId: sale.id,
      invoiceNo: sale.invoiceNo,
      customerName: sale.customerName,
      customerId: sale.customerId,
      date: now,
      status: 'Draft',
      items: sale.items,
      note: note.trim(),
      createdAt: now,
      updatedAt: now,
      deviceId: _deviceId,
      syncStatus: 'pending',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      version: 1,
      lastModifiedByDeviceId: _deviceId,
    );
    _deliveryNotes.add(deliveryNote);
    _recordSyncChange(
      entityType: 'delivery_note',
      entityId: deliveryNote.id,
      operation: 'create',
      payload: deliveryNote.toJson(),
    );
    await _saveDirty(deliveryNotes: true, sync: true);
    _touchDataRevisions(deliveryNotes: true);
    _invalidateDerivedDataCaches();
    notifyListeners();
    return deliveryNote;
  }

  Future<void> markDeliveryNoteDelivered(String id) async {
    requirePermission(AppPermission.deliveryNotesManage);
    final index = _deliveryNotes.indexWhere((item) => item.id == id);
    if (index == -1) throw ArgumentError('Delivery note not found.');
    final current = _deliveryNotes[index];
    if (current.isDeleted || current.isDelivered) return;
    final now = DateTime.now();
    final updated = _withSyncMeta<DeliveryNote>(
      current.copyWith(status: 'Delivered', deliveredAt: now, updatedAt: now),
      now,
    );
    _deliveryNotes[index] = updated;
    _recordSyncChange(
      entityType: 'delivery_note',
      entityId: id,
      operation: 'deliver',
      payload: updated.toJson(),
    );
    await _saveDirty(deliveryNotes: true, sync: true);
    _touchDataRevisions(deliveryNotes: true);
    _invalidateDerivedDataCaches();
    notifyListeners();
  }

  Future<void> deleteDeliveryNote(String id) async {
    requirePermission(AppPermission.deliveryNotesManage);
    final db = SqliteMigrationManager.database;
    if (LocalDatabaseService.isSqliteAuthoritative) {
      if (db == null) throw StateError('Delivery note database unavailable.');
      DeliveryNote? committedNote;
      await _persistBusinessAndSync(
        db,
        entityType: 'delivery_note',
        entityId: id,
        operation: 'delete',
        payload: const <String, dynamic>{},
        preparePayload: () async {
          final rows = await BusinessSqliteStore.readDeliveryNotes(db, noteId: id);
          if (rows.isEmpty) return null;
          final current = rows.single;
          if (current.isDeleted) {
            committedNote = current;
            return null;
          }
          final now = DateTime.now();
          committedNote = _withSyncMeta<DeliveryNote>(
            current.copyWith(deletedAt: now, updatedAt: now),
            now,
          );
          return committedNote!.toJson();
        },
        writeBusiness: () async {
          final deleted = committedNote!;
          final changed = await db.customUpdate(
            '''
              UPDATE delivery_notes SET deleted_at = ?, updated_at = ?,
                device_id = ?, sync_status = ?, store_id = ?, branch_id = ?,
                version = ?, last_modified_by_device_id = ?
              WHERE id = ? AND deleted_at = ''
            ''',
            variables: <Variable<Object>>[
              Variable<String>(deleted.deletedAt!.toIso8601String()),
              Variable<String>(deleted.updatedAt.toIso8601String()),
              Variable<String>(deleted.deviceId),
              Variable<String>(deleted.syncStatus),
              Variable<String>(deleted.storeId),
              Variable<String>(deleted.branchId),
              Variable<int>(deleted.version),
              Variable<String>(deleted.lastModifiedByDeviceId),
              Variable<String>(deleted.id),
            ],
          );
          if (changed != 1) {
            throw StateError('Delivery note changed during deletion.');
          }
        },
      );
      // Publish only after the SQLite transaction (including outbox) commits.
      // A replay of an already deleted note also reconciles a stale cache.
      final deleted = committedNote;
      if (deleted == null) return;
      final index = _deliveryNotes.indexWhere((item) => item.id == id);
      if (index == -1) {
        _deliveryNotes.add(deleted);
      } else {
        if (jsonEncode(_deliveryNotes[index].toJson()) ==
            jsonEncode(deleted.toJson())) return;
        _deliveryNotes[index] = deleted;
      }
      _touchDataRevisions(deliveryNotes: true);
      _invalidateDerivedDataCaches();
      notifyListeners();
      return;
    }
    final index = _deliveryNotes.indexWhere((item) => item.id == id);
    if (index == -1 || _deliveryNotes[index].isDeleted) return;
    final now = DateTime.now();
    final deleted = _withSyncMeta<DeliveryNote>(
      _deliveryNotes[index].copyWith(deletedAt: now, updatedAt: now),
      now,
    );
    _deliveryNotes[index] = deleted;
    _recordSyncChange(
      entityType: 'delivery_note',
      entityId: id,
      operation: 'delete',
      payload: deleted.toJson(),
    );
    await _saveDirty(deliveryNotes: true, sync: true);
    _touchDataRevisions(deliveryNotes: true);
    _invalidateDerivedDataCaches();
    notifyListeners();
  }
}
