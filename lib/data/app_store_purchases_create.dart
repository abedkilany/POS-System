part of 'app_store.dart';

extension _AppStorePurchasesCreate on AppStore {
  Future<Purchase> createPurchase({
    required String supplierId,
    required String supplierName,
    required List<PurchaseItem> items,
    bool receiveNow = true,
    String note = '',
    String paymentStatus = 'paid',
    String paymentMethod = 'Cash',
    double? paidAmount,
    String warehouseId = '',
    String warehouseName = '',
    String? requestId,
  }) => _serializeDraftBusinessMutation(() async {
    requirePermission(AppPermission.purchasesManage);
    _traceSync('purchases.createPurchase', 'validate_input', () {
      const PurchaseDraftService().validateItems(
        items,
        productExists: (productId) => _findProductById(productId) != null,
      );
    });
    final sqliteDb = SqliteMigrationManager.database;
    if (!LocalDatabaseService.isSqliteAuthoritative || sqliteDb == null) {
      throw StateError(
        'Purchase posting requires the SQLite authoritative store.',
      );
    }
    final intentKey = _createIntentKey('purchase', requestId);
    final intentFingerprint = _createIntentFingerprint(<Object?>[
      supplierId,
      supplierName.trim(),
      <Object?>[
        for (final item in items)
          Map<String, dynamic>.from(item.toJson())
            ..remove('lineId')
            ..remove('sourceLineId'),
      ],
      receiveNow,
      note.trim(),
      paymentStatus.trim(),
      paymentMethod.trim(),
      paidAmount,
      warehouseId.trim(),
      warehouseName.trim(),
    ]);
    if (intentKey == null && LocalDatabaseService.isSqliteAuthoritative) {
      final purchaseNoPrefix = 'PO-$_purchaseDevicePrefix-';
      final purchaseIdPrefix = 'purchase_${_purchaseDevicePrefix}_';
      final row = await sqliteDb.customSelect(
        '''
        SELECT MAX(sequence_no) AS max_sequence
        FROM (
          SELECT CAST(substr(purchase_no, length(?) + 1) AS INTEGER) AS sequence_no
          FROM purchases
          WHERE purchase_no LIKE ?
          UNION ALL
          SELECT CAST(substr(entity_id, length(?) + 1) AS INTEGER) AS sequence_no
          FROM sync_events
          WHERE entity_type = 'purchase' AND entity_id LIKE ?
        )
        ''',
        variables: <Variable<Object>>[
          Variable<String>(purchaseNoPrefix),
          Variable<String>('$purchaseNoPrefix%'),
          Variable<String>(purchaseIdPrefix),
          Variable<String>('$purchaseIdPrefix%'),
        ],
      ).getSingleOrNull();
      final persistedMax = (row?.data['max_sequence'] as num?)?.toInt() ?? 0;
      if (persistedMax > _purchaseCounter) {
        _purchaseCounter = persistedMax;
      }
    }
    if (intentKey == null) _purchaseCounter += 1;
    final now = DateTime.now();
    final purchaseTotal = items.fold<double>(
      0,
      (sum, item) => sum + item.lineTotal,
    );
    const draftService = PurchaseDraftService();
    final normalizedPaymentStatus =
        draftService.normalizePaymentStatus(paymentStatus);
    final normalizedPaymentMethod =
        draftService.normalizePaymentMethod(paymentMethod);
    final normalizedPaidAmount = normalizedPaymentStatus == 'paid'
        ? purchaseTotal
        : normalizedPaymentStatus == 'credit'
            ? 0.0
            : (paidAmount ?? 0).clamp(0, purchaseTotal).toDouble();
    final intentSuffix = intentKey?.substring('create_intent_v1_'.length);
    final purchaseId = intentSuffix == null
        ? 'purchase_${_purchaseDevicePrefix}_${_purchaseCounter.toString().padLeft(6, '0')}'
        : 'purchase_${_purchaseDevicePrefix}_intent_${intentSuffix.substring(0, 24)}';
    final purchaseNo = intentSuffix == null
        ? 'PO-$_purchaseDevicePrefix-${_purchaseCounter.toString().padLeft(6, '0')}'
        : 'PO-$_purchaseDevicePrefix-R${intentSuffix.substring(0, 16).toUpperCase()}';

    Future<Purchase> replayCommittedPurchase() async {
      var committed = (await BusinessSqliteStore.readPurchases(sqliteDb))
          .singleWhere((item) => item.id == purchaseId);
      if (receiveNow) {
        await refreshAfterDatabaseChange(AppStore._productsKey);
        await refreshAfterDatabaseChange(AppStore._productCostsKey);
        await refreshAfterDatabaseChange(AppStore._inventoryCostLayersKey);
        await refreshAfterDatabaseChange(AppStore._stockMovementsKey);
        await _refreshAccountTransactionsFromSqlite();
        if (normalizedPaidAmount > 0) {
          final paymentKey = '${committed.id}:initial-payment:v1';
          final paymentReceipt = await sqliteDb.customSelect(
            "SELECT id FROM payment_vouchers WHERE idempotency_key = ? AND deleted_at = ''",
            variables: <Variable<Object>>[Variable<String>(paymentKey)],
          ).getSingleOrNull();
          if (paymentReceipt == null) {
            committed = await _settlePurchasePayment(
              purchaseId: committed.id,
              amount: normalizedPaidAmount,
              paymentMethod: normalizedPaymentMethod,
              notes: 'Initial payment for ${committed.purchaseNo}',
              idempotencyKey: paymentKey,
            );
          } else {
            committed = (await BusinessSqliteStore.readPurchases(sqliteDb))
                .singleWhere((item) => item.id == committed.id);
            final existingIndex = _purchaseIndexForId(committed.id);
            if (existingIndex >= 0) {
              _putPurchaseAtIndex(committed, existingIndex);
            }
          }
        }
        // Payment settlement can post additional supplier ledger rows. Refresh
        // again after it completes so a recovered committed purchase cannot
        // leave the accounting cache behind the durable ledger.
        await _refreshAccountTransactionsFromSqlite();
      }
      await _ensureSyncDataLoaded();
      final hasCreateEvent = _syncChanges.any((change) =>
          change.entityType == 'purchase' &&
          change.entityId == committed.id &&
          change.operation == 'create');
      if (!hasCreateEvent) {
        _recordSyncChange(
          entityType: 'purchase',
          entityId: committed.id,
          operation: 'create',
          payload: committed.toJson(),
        );
      }
      final existingIndex = _purchaseIndexForId(committed.id);
      _putPurchaseAtIndex(
        committed,
        existingIndex < 0 ? _purchases.length : existingIndex,
      );
      await _saveDirty(
        productDerivedData: false,
        purchaseCounter: true,
        sync: true,
      );
      _touchPurchasesData();
      notifyListeners();
      return committed;
    }

    if (await _isCommittedCreateIntent(sqliteDb, intentKey, intentFingerprint)) {
      return replayCommittedPurchase();
    }
    await AccountingService.validatePurchasePayment(
      paymentMethod: normalizedPaymentMethod,
      paidAmount: normalizedPaidAmount,
      deviceId: _deviceId,
      branchId: appIdentity.branchId,
    );
    final resolvedWarehouse = _resolveWarehouseForPurchase(
      warehouseId: warehouseId,
    );
    final normalizedWarehouseName = warehouseName.trim().isEmpty
        ? resolvedWarehouse.name
        : warehouseName.trim();
    // A recently created/edited product may still have a debounced derived-data
    // write pending. Flush that snapshot before the authoritative transaction so
    // it cannot overwrite the newer purchase cost after the transaction commits.
    await _flushProductDerivedData();
    var purchase = draftService.createPurchase(
      id: purchaseId,
      purchaseNo: purchaseNo,
      supplierId: supplierId,
      supplierName: supplierName,
      items: items,
      receiveNow: receiveNow,
      paymentStatus: normalizedPaymentStatus,
      paymentMethod: normalizedPaymentMethod,
      normalizedPaidAmount: normalizedPaidAmount,
      warehouseId: resolvedWarehouse.id,
      warehouseName: normalizedWarehouseName,
      now: now,
      deviceId: _deviceId,
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      note: note,
    );
    final legacyDefaultVatRatePercent =
        await AccountingService.readDefaultVatRatePercent();
    final taxProfileIdByProductId = <String, String>{
      for (final product in _products) product.id: product.taxProfileId,
    };
    var replayedDuringTransaction = false;
    if (LocalDatabaseService.isSqliteAuthoritative) {
      final stockService = StockTransactionService(
        sqliteDb,
        deviceId: _deviceId,
        defaultStoreId: appIdentity.storeId,
        defaultBranchId: appIdentity.branchId,
        defaultSyncTarget: _stockTransactionSyncTarget,
        allowNegativeStockResolver: (_, __) => _storeProfile.allowNegativeStock,
      );
      final batchService = BatchInventoryService(sqliteDb);
      final receiptMovements = <StockMovement>[];
      final productCostPreviews = <String, ProductCost>{};
      final productPreviews = <String, Product>{};
      final resolvedPurchaseItems = List<PurchaseItem>.of(purchase.items);
      if (receiveNow) {
        for (var lineIndex = 0;
            lineIndex < purchase.items.length;
            lineIndex += 1) {
          final item = purchase.items[lineIndex];
          final product = productPreviews[item.productId] ??
              _findProductById(item.productId);
          if (product == null || !product.trackStock) continue;
          final currentCost = productCostPreviews[item.productId] ??
              _productCostFor(item.productId);
          final receivedQty = item.baseQuantity;
          final unitCost = _purchaseInventoryUnitCostPerBase(
            item,
            legacyDefaultVatRatePercent: legacyDefaultVatRatePercent,
          );
          final stockBefore = productPreviews.containsKey(item.productId)
              ? max(0.0, product.stock)
              : max(0.0, await _totalWarehouseStockFromSqlite(item.productId));
          final stockAfter = stockBefore + receivedQty;
          final averageCost = stockAfter <= 0
              ? unitCost
              : ((stockBefore * currentCost.averageCost) +
                      (receivedQty * unitCost)) /
                  stockAfter;
          final updatedCost = currentCost.copyWith(
            averageCost: averageCost,
            lastCost: unitCost,
            currencyCode: 'USD',
            updatedAt: now,
          );
          productCostPreviews[item.productId] = updatedCost;
          productPreviews[item.productId] = product.copyWith(
            stock: stockAfter,
            updatedAt: now,
          );
        }
      }
      await _traceAsync<void>('purchases.createPurchase', 'sqlite_transaction',
          () async {
        await sqliteDb.transaction(() async {
          if (await _isCommittedCreateIntent(
            sqliteDb,
            intentKey,
            intentFingerprint,
          )) {
            replayedDuringTransaction = true;
            return;
          }
          final ensuredUnifiedCutovers = <String>{};
          await BusinessSqliteStore.upsertEntityPayloads(
            sqliteDb,
            AppStore._purchasesKey,
            <Map<String, dynamic>>[purchase.toJson()],
            sortIndices: <int?>[0],
          );
          if (receiveNow) {
            for (var lineIndex = 0;
                lineIndex < purchase.items.length;
                lineIndex += 1) {
              final item = purchase.items[lineIndex];
              final product = _findProductById(item.productId);
              if (product == null || !product.trackStock) continue;
              final allocation = await _receiveUnifiedPurchaseLineInTransaction(
                sqliteDb,
                batchService: batchService,
                purchase: purchase,
                item: item,
                lineIndex: lineIndex,
                product: product,
                warehouseId: resolvedWarehouse.id,
                receivedAt: now,
                inventoryUnitCost: _purchaseInventoryUnitCostPerBase(
                  item,
                  legacyDefaultVatRatePercent: legacyDefaultVatRatePercent,
                ),
                ensuredCutovers: ensuredUnifiedCutovers,
              );
              resolvedPurchaseItems[lineIndex] = _copyPurchaseItemWith(
                item: item,
                batchAllocations: <BatchAllocation>[allocation],
              );
              receiptMovements.add(StockMovement(
                id: '${purchase.id}-$lineIndex-${allocation.batchId}-purchase-receive',
                productId: item.productId,
                productName: item.productName,
                type: 'purchase_receive',
                quantity: allocation.quantity,
                date: now,
                referenceId: purchase.id,
                referenceNo: purchase.purchaseNo,
                reason: 'Purchase received (Unified Batch)',
                unitCost: allocation.unitCost,
                warehouseId: resolvedWarehouse.id,
                warehouseName: normalizedWarehouseName,
                batchId: allocation.batchId,
                movementGroupId: purchase.id,
                documentLineId:
                    _stablePurchaseLineId(purchase, item, lineIndex),
                idempotencyKey:
                    '${purchase.id}:purchase_receive:$lineIndex:${allocation.batchId}',
                createdAt: now,
                updatedAt: now,
                deviceId: purchase.deviceId,
                syncStatus: purchase.syncStatus,
                storeId: purchase.storeId,
                branchId: purchase.branchId,
                version: purchase.version,
                lastModifiedByDeviceId: purchase.lastModifiedByDeviceId,
              ));
            }
            purchase = purchase.copyWith(items: resolvedPurchaseItems);
            Supplier? snapshotSupplier;
            for (final candidate in _suppliers) {
              if (candidate.id == purchase.supplierId && !candidate.isDeleted) {
                snapshotSupplier = candidate;
                break;
              }
            }
            purchase = purchase.copyWith(
              postedSnapshot: PostedDocumentSnapshotService.forPurchase(
                purchase: purchase,
                profile: _storeProfile,
                supplier: snapshotSupplier,
                user: _activeUser,
                role: _currentUserRole,
                displayedPaidAmount: normalizedPaidAmount,
                displayedPaymentStatus:
                    normalizedPaidAmount >= purchaseTotal - 0.000001
                        ? 'paid'
                        : normalizedPaidAmount > 0
                            ? 'partial'
                            : normalizedPaymentStatus,
                taxProfileIdByProductId: taxProfileIdByProductId,
                legacyDefaultVatRatePercent: legacyDefaultVatRatePercent,
              ),
            );
            await BusinessSqliteStore.upsertEntityPayloads(
              sqliteDb,
              AppStore._purchasesKey,
              <Map<String, dynamic>>[purchase.toJson()],
              sortIndices: <int?>[0],
            );
            await stockService.recordMovementsInTransaction(
              operationType: 'purchase_receive',
              documentType: 'purchase',
              documentId: purchase.id,
              movementGroupId: purchase.id,
              idempotencyKey: '${purchase.id}:purchase_receive',
              movements: receiptMovements,
              storeId: purchase.storeId,
              branchId: purchase.branchId,
              deviceId: purchase.deviceId,
              skipExistingMovementLookup: true,
            );
            await _assertUnifiedBatchMovementBalancesInTransaction(
              batchService,
              receiptMovements,
            );
            if (productCostPreviews.isNotEmpty) {
              await BusinessSqliteStore.upsertEntityPayloads(
                sqliteDb,
                AppStore._productCostsKey,
                productCostPreviews.values
                    .map((item) => item.toJson())
                    .toList(growable: false),
              );
              await BusinessSqliteStore.upsertEntityPayloads(
                sqliteDb,
                AppStore._productsKey,
                productPreviews.values
                    .map((item) => item.toJson())
                    .toList(growable: false),
              );
            }
          }
          if (receiveNow) {
            final accountingPosted = await AccountingService.recordPurchase(
              purchase,
              paymentPostedSeparately: true,
              withinExistingTransaction: true,
            );
            if (!accountingPosted) {
              throw StateError(
                'Purchase accounting posting failed; the purchase transaction was rolled back.',
              );
            }
            await _requirePostedJournalInTransaction(
              sqliteDb,
              referenceType: 'purchase',
              referenceId: purchase.id,
              failureMessage:
                  'Purchase journal was not persisted; the purchase transaction was rolled back.',
            );
            await _persistAccountTransactionInExistingTransaction(
              sqliteDb,
              AccountTransaction(
                id: '${purchase.id}-purchase-invoice',
                accountType: 'supplier',
                accountId: purchase.supplierId,
                accountName: purchase.supplierName,
                date: purchase.date,
                type: 'purchaseInvoice',
                referenceId: purchase.id,
                referenceNo: purchase.purchaseNo,
                credit: purchase.subtotal,
                note: 'Purchase invoice ${purchase.purchaseNo}',
                createdAt: now,
                updatedAt: now,
                deviceId: _deviceId,
                storeId: appIdentity.storeId,
                branchId: appIdentity.branchId,
                lastModifiedByDeviceId: _deviceId,
              ),
            );
          }
          await _saveCreateIntent(sqliteDb, intentKey, intentFingerprint);
        });
      });
      if (replayedDuringTransaction) return replayCommittedPurchase();
      if (receiveNow) {
        await refreshAfterDatabaseChange(AppStore._productsKey);
        await refreshAfterDatabaseChange(AppStore._productCostsKey);
        await refreshAfterDatabaseChange(AppStore._inventoryCostLayersKey);
        await refreshAfterDatabaseChange(AppStore._stockMovementsKey);
        if (normalizedPaidAmount > 0) {
          purchase = await _settlePurchasePayment(
            purchaseId: purchase.id,
            amount: normalizedPaidAmount,
            paymentMethod: normalizedPaymentMethod,
            notes: 'Initial payment for ${purchase.purchaseNo}',
            idempotencyKey: '${purchase.id}:initial-payment:v1',
            date: now,
          );
        }
      }
      _traceSync('purchases.createPurchase', 'memory_ledger_and_sync', () {
        _putPurchaseAtIndex(purchase, _purchases.length);
        _recordSyncChange(
          entityType: 'purchase',
          entityId: purchase.id,
          operation: 'create',
          payload: purchase.toJson(),
        );
      });
      // Purchase accounting + supplier ledger were committed atomically above.
      // Do not write the financial ledger a second time after commit.
      await _saveDirty(
        // Product costs and FIFO layers were committed and refreshed by the
        // authoritative purchase transaction above. Scheduling the legacy
        // derived-data flush here can replay that pre-sale snapshot after a
        // subsequent sale and overwrite its direct FIFO layer consumption.
        productDerivedData: false,
        purchaseCounter: true,
        sync: true,
      );
      _touchPurchasesData();
      notifyListeners();
      return purchase;
    }
    if (receiveNow && normalizedPaidAmount > 0) {
      throw StateError(
          'Purchase payments require the SQLite authoritative store.');
    }
    _putPurchaseAtIndex(purchase, _purchases.length);
    _recordSyncChange(
      entityType: 'purchase',
      entityId: purchase.id,
      operation: 'create',
      payload: purchase.toJson(),
    );
    if (receiveNow) {
      _applyPurchaseStock(purchase, now);
    }
    await _saveDirty(
      purchases: true,
      products: receiveNow,
      productDerivedData: receiveNow,
      stockMovements: receiveNow,
      accountTransactions: receiveNow,
      purchaseCounter: true,
      sync: true,
    );
    if (receiveNow) {
      final accountingPosted = await _schedulePurchaseAccounting(purchase);
      if (accountingPosted) {
        await _recordPurchaseLedger(purchase, now);
        await _saveDirty(accountTransactions: true);
      }
    }
    unawaited(
      AppLogger.info(
        area: 'purchases',
        action: 'create_purchase',
        message: 'Purchase created successfully.',
        details:
            'purchaseId=${purchase.id} purchaseNo=${purchase.purchaseNo} total=$purchaseTotal receiveNow=$receiveNow',
        userId: _activeUser?.id ?? '',
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        devicePlatform: appIdentity.platform.name,
        deviceModel: appIdentity.deviceName.isNotEmpty
            ? appIdentity.deviceName
            : _deviceId,
        isImportant: true,
      ),
    );
    unawaited(
      AuditLogger.record(
        entityType: 'purchase',
        entityId: purchase.id,
        action: 'create',
        summary: 'Purchase created',
        details: jsonEncode(purchase.toJson()),
        userId: _activeUser?.id ?? '',
        userName: _actorName(),
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        deviceId: _deviceId,
        sourceModule: 'purchases',
        isImportant: true,
      ),
    );
    _touchPurchasesData();
    notifyListeners();
    return purchase;
  });
}
