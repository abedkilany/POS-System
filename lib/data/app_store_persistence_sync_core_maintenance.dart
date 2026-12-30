part of 'app_store.dart';

const String _factoryResetReceiptKey = 'factory_reset_completed_operations_v1';

List<String> _factoryResetReceiptIds() {
  final raw = LocalDatabaseService.getString(_factoryResetReceiptKey) ?? '';
  try {
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded.map((value) => value.toString()).toSet().toList();
    }
  } catch (_) {
    // Ignore a malformed prior receipt mirror; a new transaction will replace
    // it with a valid durable receipt set.
  }
  return const <String>[];
}

Future<void> _recordFactoryResetReceipt(String operationId) async {
  final receipts = _factoryResetReceiptIds();
  if (receipts.contains(operationId)) return;
  receipts.add(operationId);
  await LocalDatabaseService.setString(
    _factoryResetReceiptKey,
    jsonEncode(receipts),
  );
}

extension _AppStorePersistenceSyncCoreMaintenance on AppStore {
  Future<void> factoryResetLocalDevice({
    bool enforcePermission = true,
    bool preserveAdminUsers = false,
    String? operationId,
    Future<void> Function()? persistCompletion,
  }) async {
    if (enforcePermission) {
      requirePermission(AppPermission.settingsManage);
      _requireSensitiveActionAuthorization(SensitiveAction.databaseDestructive);
    }
    final stableOperationId = operationId?.trim() ?? '';
    if (stableOperationId.isNotEmpty &&
        _factoryResetReceiptIds().contains(stableOperationId)) {
      return;
    }
    if (persistCompletion == null && stableOperationId.isEmpty) {
      await _writeFactoryReset(
        enforcePermission: enforcePermission,
        preserveAdminUsers: preserveAdminUsers,
      );
    } else {
      final previousDeviceId = _deviceId;
      final previousUser = _activeUser;
      var replayedCompletedIntent = false;
      await LocalDatabaseService.flushPendingWrites();
      try {
        await LocalDatabaseService.runSqliteAuthoritativeTransaction(() async {
          if (stableOperationId.isNotEmpty &&
              _factoryResetReceiptIds().contains(stableOperationId)) {
            replayedCompletedIntent = true;
            return;
          }
          await _writeFactoryReset(
            enforcePermission: enforcePermission,
            preserveAdminUsers: preserveAdminUsers,
            deferRecoveryKeyWrite: true,
          );
          await LocalDatabaseService.flushPendingWrites();
          await persistCompletion?.call();
          if (stableOperationId.isNotEmpty) {
            await _recordFactoryResetReceipt(stableOperationId);
          }
        });
      } catch (_) {
        await LocalDatabaseService.refreshSqliteMirrorAfterRollback();
        _deviceId = previousDeviceId;
        _activeUser = previousUser;
        await _reloadAllAfterDatabaseChange();
        rethrow;
      }
      if (replayedCompletedIntent) return;
    }
    notifyListeners();
  }

  Future<void> _writeFactoryReset({
    required bool enforcePermission,
    required bool preserveAdminUsers,
    bool deferRecoveryKeyWrite = false,
  }) async {
    await AuditLogger.record(
      entityType: 'database',
      entityId: appIdentity.storeId,
      action: 'factory_reset_started',
      summary: 'Local device factory reset started',
      details: 'enforcePermission=$enforcePermission',
      userId: _activeUser?.id ?? '',
      userName: _activeUser?.username ?? '',
      storeId: appIdentity.storeId,
      branchId: appIdentity.branchId,
      sessionId: _deviceId,
      traceId: _deviceId,
      deviceId: _deviceId,
      sourceModule: 'database',
      isImportant: true,
    );
    _products.clear();
    _customers
      ..clear()
      ..add(_walkInCustomer);
    _sales.clear();
    _suppliers.clear();
    _supplierProductPrices.clear();
    _expenses.clear();
    _purchases.clear();
    _stockMovements.clear();
    _accountTransactions.clear();
    _purchaseIndexById.clear();
    _expenseIndexById.clear();
    _accountTransactionIndexById.clear();
    _stockMovementIndexById.clear();
    _touchPurchasesData();
    _touchExpensesData();
    _categories.clear();
    _brands.clear();
    _units.clear();
    _syncChanges.clear();
    _syncQueue.clear();
    _invoiceCounter = 0;
    _purchaseCounter = 0;
    _storeProfile = StoreProfile.defaults;
    AccountingService.configureMoneyPolicy(_storeProfile);
    _activeUser = null;
    _rememberLogin = false;
    if (!preserveAdminUsers) {
      _users.clear();
      _roles.clear();
      await _ensureDefaultAdminUser();
    }
    _deviceId = _generatePrefixedId('DV');
    _appIdentity = AppIdentity.defaults(
      deviceId: _deviceId,
      platform: _detectPlatform(),
    ).copyWith(deviceRole: DeviceRole.standalone, syncMode: SyncMode.localOnly);
    await LocalDatabaseService.setString(AppStore._deviceIdKey, _deviceId);
    await LocalDatabaseService.setString(
      AppStore._appIdentityKey,
      jsonEncode((deferRecoveryKeyWrite
              ? _appIdentity!.copyWith(recoveryKey: '')
              : _appIdentity!)
          .toJson()),
    );
    await LocalDatabaseService.setString(AppStore._activeUserKey, '');
    await LocalDatabaseService.setString(AppStore._rememberLoginKey, 'false');
    if (_wants('syncChanges') ||
        _wants('syncQueue') ||
        _wants('localDatabaseEntries')) {
      await LocalDatabaseService.deleteString('direct_last_pull_cursor');
    }
    await LocalDatabaseService.deleteString('lan_sync_settings_v2');
    _touchDataRevisions(
      products: true,
      customers: true,
      sales: true,
      suppliers: true,
      supplierProductPrices: true,
      expenses: true,
      purchases: true,
      stockMovements: true,
      accountTransactions: true,
      storeProfile: true,
    );
    _invalidateDerivedDataCaches();
    await _saveAll();
  }

  bool _hasPendingSyncFor(String entityType, String entityId) {
    final changesById = {for (final change in _syncChanges) change.id: change};
    final pendingChangeIds = _syncQueue
        .where((item) {
          if (item.status == 'synced') return false;
          final change = changesById[item.changeId];
          // Stale pending queue rows tied to already-synced local drafts must
          // not protect those draft changes from compaction.
          if (change != null && change.isSynced && change.sequence <= 0) {
            return false;
          }
          return true;
        })
        .map((item) => item.changeId)
        .toSet();
    return _syncChanges.any(
      (change) =>
          pendingChangeIds.contains(change.id) &&
          change.entityType == entityType &&
          change.entityId == entityId,
    );
  }

  Future<int> cleanupSoftDeletedRecords({
    Duration retention = const Duration(days: 30),
  }) async {
    final cutoff = DateTime.now().subtract(retention);
    bool expired(DateTime? deletedAt) =>
        deletedAt != null && deletedAt.isBefore(cutoff);
    final hasExpiredTombstones = <DateTime?>[
      ..._products.map((item) => item.deletedAt),
      ..._customers.map((item) => item.deletedAt),
      ..._suppliers.map((item) => item.deletedAt),
      ..._supplierProductPrices.map((item) => item.deletedAt),
      ..._expenses.map((item) => item.deletedAt),
      ..._categories.map((item) => item.deletedAt),
      ..._brands.map((item) => item.deletedAt),
      ..._units.map((item) => item.deletedAt),
      ..._sales.map((item) => item.deletedAt),
      ..._purchases.map((item) => item.deletedAt),
    ].any(expired);
    if (!hasExpiredTombstones) return 0;
    final dbBeforeBackup = SqliteMigrationManager.database;
    final identityBeforeBackup = appIdentity;
    final recoveryKey = identityBeforeBackup.recoveryKey.trim();
    // Background sync can continue without purging when this device cannot
    // produce an attributable, verified recovery backup.
    if (dbBeforeBackup == null ||
        !hasPermission(AppPermission.backupExport) ||
        recoveryKey.length < 8) {
      return 0;
    }
    final encryptedBackup = await recovery.exportEncryptedBackupJson(recoveryKey);
    final backupJson = recovery.decryptBackupJson(encryptedBackup, recoveryKey);
    if (!recovery.validateBackupJson(backupJson).isValid ||
        !identical(SqliteMigrationManager.database, dbBeforeBackup) ||
        appIdentity.storeId != identityBeforeBackup.storeId ||
        appIdentity.branchId != identityBeforeBackup.branchId ||
        appIdentity.recoveryKey.trim() != recoveryKey) {
      throw StateError('Tombstone cleanup backup or store scope could not be verified.');
    }

    final productsBefore = List<Product>.of(_products);
    final customersBefore = List<Customer>.of(_customers);
    final suppliersBefore = List<Supplier>.of(_suppliers);
    final supplierProductPricesBefore =
        List<SupplierProductPrice>.of(_supplierProductPrices);
    final expensesBefore = List<Expense>.of(_expenses);
    final categoriesBefore = List<CatalogItem>.of(_categories);
    final brandsBefore = List<CatalogItem>.of(_brands);
    final unitsBefore = List<CatalogItem>.of(_units);
    final salesBefore = List<Sale>.of(_sales);
    final purchasesBefore = List<Purchase>.of(_purchases);
    var removed = 0;
    var productsChanged = false;
    var catalogChanged = false;
    var customersChanged = false;
    var suppliersChanged = false;
    var supplierProductPricesChanged = false;
    var expensesChanged = false;
    var salesChanged = false;
    var purchasesChanged = false;

    final beforeProducts = _products.length;
    _products.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('product', item.id) &&
          !_isProductReferenced(item.id),
    );
    removed += beforeProducts - _products.length;
    productsChanged = productsChanged || beforeProducts != _products.length;

    final beforeCustomers = _customers.length;
    _customers.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          item.id != 'walk_in' &&
          !_hasPendingSyncFor('customer', item.id) &&
          !_sales.any((sale) => sale.customerId == item.id) &&
          !_saleQuotations.any((quote) => quote.customerId == item.id) &&
          !_deliveryNotes.any((note) => note.customerId == item.id),
    );
    removed += beforeCustomers - _customers.length;
    customersChanged = customersChanged || beforeCustomers != _customers.length;

    final beforeSuppliers = _suppliers.length;
    _suppliers.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('supplier', item.id) &&
          !_purchases.any((purchase) => purchase.supplierId == item.id) &&
          !_supplierProductPrices.any((price) => price.supplierId == item.id),
    );
    removed += beforeSuppliers - _suppliers.length;
    suppliersChanged = suppliersChanged || beforeSuppliers != _suppliers.length;

    final beforeSupplierProductPrices = _supplierProductPrices.length;
    _supplierProductPrices.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('supplier_product_price', item.id),
    );
    removed += beforeSupplierProductPrices - _supplierProductPrices.length;
    supplierProductPricesChanged = supplierProductPricesChanged ||
        beforeSupplierProductPrices != _supplierProductPrices.length;

    final beforeExpenses = _expenses.length;
    _expenses.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('expense', item.id) &&
          !_accountTransactions
              .any((transaction) => transaction.referenceId == item.id),
    );
    removed += beforeExpenses - _expenses.length;
    expensesChanged = expensesChanged || beforeExpenses != _expenses.length;

    final beforeCategories = _categories.length;
    _categories.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('category', item.id) &&
          !_products.any((product) => product.category == item.name),
    );
    removed += beforeCategories - _categories.length;
    catalogChanged = catalogChanged || beforeCategories != _categories.length;

    final beforeBrands = _brands.length;
    _brands.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('brand', item.id) &&
          !_products.any((product) => product.brand == item.name),
    );
    removed += beforeBrands - _brands.length;
    catalogChanged = catalogChanged || beforeBrands != _brands.length;

    final beforeUnits = _units.length;
    _units.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('unit', item.id) &&
          !_products.any((product) => product.unit == item.name),
    );
    removed += beforeUnits - _units.length;
    catalogChanged = catalogChanged || beforeUnits != _units.length;

    final beforeSales = _sales.length;
    _sales.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('sale', item.id) &&
          !_stockMovements.any((movement) => movement.referenceId == item.id) &&
          !_accountTransactions
              .any((transaction) => transaction.referenceId == item.id),
    );
    removed += beforeSales - _sales.length;
    salesChanged = salesChanged || beforeSales != _sales.length;

    final beforePurchases = _purchases.length;
    _purchases.removeWhere(
      (item) =>
          expired(item.deletedAt) &&
          !_hasPendingSyncFor('purchase', item.id) &&
          !_inventoryCostLayers.any((layer) => layer.purchaseId == item.id) &&
          !_stockMovements.any((movement) => movement.referenceId == item.id) &&
          !_accountTransactions
              .any((transaction) => transaction.referenceId == item.id),
    );
    removed += beforePurchases - _purchases.length;
    purchasesChanged = purchasesChanged || beforePurchases != _purchases.length;

    if (removed > 0) {
      final deletions = <String, Set<String>>{
        BusinessSqliteStore.productsKey: productsBefore
            .where((item) => !_products.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.customersKey: customersBefore
            .where((item) => !_customers.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.suppliersKey: suppliersBefore
            .where((item) => !_suppliers.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.supplierProductPricesKey:
            supplierProductPricesBefore
                .where((item) => !_supplierProductPrices
                    .any((live) => live.id == item.id))
                .map((item) => item.id)
                .toSet(),
        BusinessSqliteStore.expensesKey: expensesBefore
            .where((item) => !_expenses.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.categoriesKey: categoriesBefore
            .where((item) => !_categories.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.brandsKey: brandsBefore
            .where((item) => !_brands.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.unitsKey: unitsBefore
            .where((item) => !_units.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.salesKey: salesBefore
            .where((item) => !_sales.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
        BusinessSqliteStore.purchasesKey: purchasesBefore
            .where((item) => !_purchases.any((live) => live.id == item.id))
            .map((item) => item.id)
            .toSet(),
      };
      final db = SqliteMigrationManager.database;
      try {
        if (db == null) {
          throw StateError(
            'Tombstone cleanup requires SQLite for an atomic physical purge.',
          );
        }
        final createdAt = DateTime.now().toUtc();
        final backupReceipt = jsonEncode(<String, Object?>{
          'version': 2,
          'createdAt': createdAt.toIso8601String(),
          'storeId': identityBeforeBackup.storeId,
          'branchId': identityBeforeBackup.branchId,
          'sha256': sha256.convert(utf8.encode(encryptedBackup)).toString(),
          'entityIds': deletions.values.expand((ids) => ids).toList()..sort(),
          'encryptedBackup': encryptedBackup,
        });
        await db.transaction(() async {
          await BusinessSqliteStore.saveKeyJson(
            db,
            'tombstone_cleanup_verified_backup_v1',
            backupReceipt,
          );
          for (final entry in deletions.entries) {
            await BusinessSqliteStore.deleteEntityIds(
              db,
              entry.key,
              entry.value,
            );
          }
        });
      } catch (_) {
        _products
          ..clear()
          ..addAll(productsBefore);
        _customers
          ..clear()
          ..addAll(customersBefore);
        _suppliers
          ..clear()
          ..addAll(suppliersBefore);
        _supplierProductPrices
          ..clear()
          ..addAll(supplierProductPricesBefore);
        _expenses
          ..clear()
          ..addAll(expensesBefore);
        _categories
          ..clear()
          ..addAll(categoriesBefore);
        _brands
          ..clear()
          ..addAll(brandsBefore);
        _units
          ..clear()
          ..addAll(unitsBefore);
        _sales
          ..clear()
          ..addAll(salesBefore);
        _purchases
          ..clear()
          ..addAll(purchasesBefore);
        rethrow;
      }
      if (productsChanged) {
        _rebuildProductIndexes();
        _rebuildProductPricingLookupCaches();
      }
      if (customersChanged) {
        _rebuildCustomerIndexes();
      }
      if (suppliersChanged) {
        _rebuildSupplierIndexes();
      }
      if (supplierProductPricesChanged) {
        _markSingleSupplierPerProductAsPreferred();
      }
      if (expensesChanged) {
        _rebuildExpenseIndexes();
      }
      if (purchasesChanged) {
        _rebuildPurchaseIndexes();
      }
      _touchDataRevisions(
        products: productsChanged || catalogChanged,
        customers: customersChanged,
        sales: salesChanged,
        suppliers: suppliersChanged,
        supplierProductPrices: supplierProductPricesChanged,
        expenses: expensesChanged,
        purchases: purchasesChanged,
      );
      if (productsChanged ||
          customersChanged ||
          suppliersChanged ||
          supplierProductPricesChanged ||
          expensesChanged ||
          salesChanged ||
          purchasesChanged) {
        _warehouseStockCacheDirty = true;
        _accountLedgerCacheDirty = true;
      }
      notifyListeners();
    }
    return removed;
  }

  Future<BusinessDataIntegrityResult> verifyLocalBusinessDataIntegrity() async {
    final problems = <String>[];
    // Historical documents may reference soft-deleted catalog records.
    // Those records still exist and are valid referential targets; only a
    // truly absent entity should fail the business-data integrity check.
    final productIds = _products.map((item) => item.id).toSet();
    final supplierIds = _suppliers.map((item) => item.id).toSet();

    for (final price in _supplierProductPrices.where(
      (item) => !item.isDeleted,
    )) {
      if (!productIds.contains(price.productId)) {
        problems.add(
          'Supplier price ${price.id} references missing product ${price.productId}',
        );
      }
      if (!supplierIds.contains(price.supplierId)) {
        problems.add(
          'Supplier price ${price.id} references missing supplier ${price.supplierId}',
        );
      }
    }

    final activePriceKeys = <String>{};
    for (final price in _supplierProductPrices.where(
      (item) => !item.isDeleted,
    )) {
      final key = '${price.productId}::${price.supplierId}';
      if (!activePriceKeys.add(key)) {
        problems.add(
          'Duplicate supplier price for product ${price.productId} and supplier ${price.supplierId}',
        );
      }
    }

    for (final sale in _sales.where((item) => !item.isDeleted)) {
      if (sale.invoiceNo.trim().isEmpty) {
        problems.add('Sale ${sale.id} has no invoice number');
      }
      if (sale.items.isEmpty) {
        problems.add('Sale ${sale.invoiceNo} has no line items');
      }
      for (final item in sale.items) {
        if (!productIds.contains(item.productId)) {
          problems.add(
            'Sale ${sale.invoiceNo} references missing product ${item.productId}',
          );
        }
      }
      // Sale line count is not a valid proxy for stock-movement count:
      // non-stock/service/correction lines, returns, and legacy posted Sales
      // can legitimately have no sale movement. Dedicated inventory integrity
      // checks own movement/batch consistency instead.
    }

    for (final purchase in _purchases.where((item) => !item.isDeleted)) {
      if (purchase.items.isEmpty) {
        problems.add('Purchase ${purchase.id} has no line items');
      }
      for (final item in purchase.items) {
        if (!productIds.contains(item.productId)) {
          problems.add(
            'Purchase ${purchase.id} references missing product ${item.productId}',
          );
        }
      }
    }

    return BusinessDataIntegrityResult(
      ok: problems.isEmpty,
      message: problems.isEmpty
          ? 'Business data integrity check passed.'
          : problems.take(8).join('; '),
      problemCount: problems.length,
    );
  }


  Future<void> updateStoreProfile(StoreProfile profile, {String? requestId}) {
    requirePermission(AppPermission.settingsManage);
    final actor = _activeUser?.id ?? '';
    final storeId = appIdentity.storeId;
    if (requestId != null &&
        (requestId.trim().isEmpty || requestId.length > 128)) {
      throw ArgumentError('Invalid store profile request ID.');
    }
    return _serializeSyncMaintenance(() async {
      requirePermission(AppPermission.settingsManage);
      if ((_activeUser?.id ?? '') != actor || appIdentity.storeId != storeId) {
        throw StateError('Store profile session changed.');
      }
      if (LocalDatabaseService.isSqliteAuthoritative && _wants('storeProfile')) {
        final db = SqliteMigrationManager.database;
        if (db == null) throw StateError('Store profile database is unavailable.');
        final normalizedProfile = profile.withMergedLogoAssetsFrom(_storeProfile);
        final raw = jsonEncode(normalizedProfile.toJson());
        final syncPayload = normalizedProfile.toSyncJson();
        final syncRaw = jsonEncode(syncPayload);
        final fingerprint = sha256.convert(utf8.encode(jsonEncode(profile.toJson()))).toString();
        final receiptKey = requestId == null ? null :
            'store_profile_receipt_v1_${sha256.convert(utf8.encode(jsonEncode([storeId, actor, requestId])))}';
        Future<String?> durableValue(String key) async {
          final row = await db.customSelect(
            'SELECT value FROM settings WHERE key = ?',
            variables: [Variable<String>(key)],
          ).getSingleOrNull();
          return row?.read<String>('value');
        }
        Future<void> saveReceipt() async {
          if (receiptKey != null) {
            await BusinessSqliteStore.saveKeyJson(db, receiptKey, fingerprint);
          }
        }
        var changed = false;
        Future<void> writeProfile() async {
          await BusinessSqliteStore.saveKeyJson(db, AppStore._storeProfileKey, raw);
          await saveReceipt();
          changed = true;
        }

        await _persistBusinessAndSync(
          db,
          entityType: 'store_profile',
          entityId: 'store',
          operation: 'update',
          payload: syncPayload,
          preparePayload: () async {
            requirePermission(AppPermission.settingsManage);
            if ((_activeUser?.id ?? '') != actor || appIdentity.storeId != storeId) {
              throw StateError('Store profile session changed.');
            }
            if (receiptKey != null) {
              final prior = await durableValue(receiptKey);
              if (prior != null) {
                if (prior != fingerprint) {
                  throw StateError('Store profile request ID already used for different data.');
                }
                return null;
              }
            }
            final previous = await durableValue(AppStore._storeProfileKey);
            if (previous == raw) {
              await saveReceipt();
              return null;
            }
            if (previous != null && previous.isNotEmpty) {
              StoreProfile? previousProfile;
              try {
                previousProfile = StoreProfile.fromJson(
                  jsonDecode(previous) as Map<String, dynamic>,
                );
              } on FormatException {
                // The current profile can replace an invalid stored JSON value.
              } on TypeError {
                // A stored value from a different schema is likewise replaceable.
              }
              if (previousProfile != null &&
                  jsonEncode(previousProfile.toSyncJson()) == syncRaw) {
                // Hardware and output configuration affect only this device.
                await writeProfile();
                return null;
              }
            }
            return syncPayload;
          },
          writeBusiness: writeProfile,
        );
        if (!changed) return;
        LocalDatabaseService.publishCommittedStoreProfile(raw);
        _storeProfile = normalizedProfile;
        AccountingService.configureMoneyPolicy(_storeProfile);
        _touchDataRevisions(storeProfile: true);
        notifyListeners();
        return;
      }
      if (requestId != null) {
        throw StateError('Durable store profile replay requires SQLite.');
      }
      final normalizedProfile = profile.withMergedLogoAssetsFrom(_storeProfile);
      final syncPayload = normalizedProfile.toSyncJson();
      final syncChanged = jsonEncode(_storeProfile.toSyncJson()) !=
          jsonEncode(syncPayload);
      if (_wants('storeProfile')) {
        _storeProfile = normalizedProfile;
        AccountingService.configureMoneyPolicy(_storeProfile);
      }
      if (syncChanged) {
        _recordSyncChange(
          entityType: 'store_profile',
          entityId: 'store',
          operation: 'update',
          payload: syncPayload,
        );
      }
      await _saveDirty(storeProfile: true, sync: syncChanged);
      notifyListeners();
    });
  }

  Future<void> updateTaxConfiguration({
    required List<TaxProfile> profiles,
    required String defaultTaxProfileId,
    String? requestId,
  }) =>
      _writeTaxConfiguration(
        profiles: profiles,
        defaultTaxProfileId: defaultTaxProfileId,
        requestId: requestId,
      );

  Future<void> _writeTaxConfiguration({
    required List<TaxProfile> profiles,
    required String defaultTaxProfileId,
    required String? requestId,
    double? requestedStandardRate,
  }) async {
    requirePermission(AppPermission.accountingManage);
    if (profiles.isEmpty) {
      throw ArgumentError('At least one tax profile is required.');
    }
    final normalized = <TaxProfile>[];
    final ids = <String>{};
    final codes = <String>{};
    for (final source in profiles) {
      final id = source.id.trim();
      final code = source.code.trim().toUpperCase();
      final name = source.name.trim();
      if (id.isEmpty || code.isEmpty || name.isEmpty) {
        throw ArgumentError('Tax profile id, code, and name are required.');
      }
      if (!ids.add(id)) {
        throw ArgumentError('Duplicate tax profile id: $id');
      }
      if (!codes.add(code)) {
        throw ArgumentError('Duplicate tax profile code: $code');
      }
      final rate = source.treatment == TaxTreatment.standard
          ? (source.ratePercent.isFinite
              ? source.ratePercent.clamp(0, 100).toDouble()
              : 0.0)
          : 0.0;
      normalized.add(source.copyWith(
        id: id,
        code: code,
        name: name,
        ratePercent: rate,
      ));
    }
    final requestedDefault = defaultTaxProfileId.trim();
    TaxProfile? defaultProfile;
    for (final profile in normalized) {
      if (profile.id == requestedDefault && profile.isActive) {
        defaultProfile = profile;
        break;
      }
    }
    if (defaultProfile == null) {
      throw ArgumentError('Default tax profile must be active and available.');
    }
    final defaultId = defaultProfile.id;
    final actor = _activeUser?.id ?? '';
    final identity = appIdentity;
    final cleanedRequestId = requestId?.trim();
    if (cleanedRequestId != null &&
        (cleanedRequestId.isEmpty || cleanedRequestId.length > 128)) {
      throw ArgumentError('Invalid tax configuration request ID.');
    }
    final operationPayload = requestedStandardRate == null
        ? [
            'configure',
            defaultId,
            normalized.map((profile) => profile.toJson()).toList(),
          ]
        : ['standardRate', requestedStandardRate];
    final fingerprint = sha256.convert(utf8.encode(jsonEncode(operationPayload))).toString();

    void requireCurrentActor() {
      requirePermission(AppPermission.accountingManage);
      if ((_activeUser?.id ?? '') != actor ||
          appIdentity.storeId != identity.storeId ||
          appIdentity.branchId != identity.branchId) {
        throw StateError('Tax configuration session changed.');
      }
    }

    await _serializeSyncMaintenance(() async {
      requireCurrentActor();
      final sqliteDb = LocalDatabaseService.isSqliteAuthoritative
          ? SqliteMigrationManager.database
          : null;
      Future<void> validateAssignments() async {
        final activeProfileIds = normalized
            .where((profile) => profile.isActive)
            .map((profile) => profile.id)
            .toSet();
        String orphanedProfileId = '';
        String orphanedProductCode = '';
        if (sqliteDb != null) {
          final rows = await sqliteDb.customSelect(
            '''
            SELECT code, tax_profile_id
            FROM products
            WHERE deleted_at = '' AND is_active = 1 AND tax_profile_id <> ''
            ''',
          ).get();
          for (final row in rows) {
            final assigned = row.data['tax_profile_id']?.toString().trim() ?? '';
            if (assigned.isNotEmpty && !activeProfileIds.contains(assigned)) {
              orphanedProfileId = assigned;
              orphanedProductCode = row.data['code']?.toString() ?? '';
              break;
            }
          }
        } else {
          for (final product in _products) {
            if (product.isDeleted || !product.isActive) continue;
            final assigned = product.taxProfileId.trim();
            if (assigned.isNotEmpty && !activeProfileIds.contains(assigned)) {
              orphanedProfileId = assigned;
              orphanedProductCode = product.code;
              break;
            }
          }
        }
        if (orphanedProfileId.isNotEmpty) {
          throw StateError(
            'Tax profile $orphanedProfileId is still assigned to product '
            '$orphanedProductCode. Reassign the product before removing or '
            'deactivating that tax profile.',
          );
        }

      }

      final next = _storeProfile.copyWith(
        taxProfiles: List<TaxProfile>.unmodifiable(normalized),
        defaultTaxProfileId: defaultId,
        taxConfigurationVersion: 1,
      );
      final standard = normalized.where(
        (profile) => profile.id == TaxProfile.standardId &&
            profile.treatment == TaxTreatment.standard,
      ).firstOrNull;
      final payload = next.toSyncJson();
      if (sqliteDb == null) {
        if (cleanedRequestId != null) {
          throw StateError('Durable tax configuration replay requires SQLite.');
        }
        await validateAssignments();
        _storeProfile = next;
        AccountingService.configureMoneyPolicy(next);
        _recordSyncChange(
          entityType: 'store_profile',
          entityId: 'store',
          operation: 'update',
          payload: payload,
        );
        await _saveDirty(storeProfile: true, sync: true);
        if (standard != null) {
          await AccountingService.updateDefaultVatRatePercent(
            standard.ratePercent, authorization: this,
          );
        }
        notifyListeners();
        return;
      }

      final scope = jsonEncode([identity.storeId, identity.branchId, actor, cleanedRequestId]);
      final receiptKey = cleanedRequestId == null
          ? null
          : 'tax_configuration_receipt_v1_${sha256.convert(utf8.encode(scope))}';
      final raw = jsonEncode(next.toJson());
      var replay = false;
      final changed = await _persistBusinessAndSync(
        sqliteDb,
        entityType: 'store_profile',
        entityId: 'store',
        operation: 'update',
        payload: payload,
        preparePayload: () async {
          requireCurrentActor();
          if (receiptKey != null) {
            final prior = await sqliteDb.customSelect(
              'SELECT value FROM settings WHERE key = ?',
              variables: [Variable<String>(receiptKey)],
            ).getSingleOrNull();
            if (prior != null) {
              if (prior.read<String>('value') != fingerprint) {
                throw StateError('Tax configuration request ID already used for different data.');
              }
              replay = true;
              return null;
            }
          }
          await validateAssignments();
          return payload;
        },
        writeBusiness: () async {
          await BusinessSqliteStore.saveKeyJson(sqliteDb, AppStore._storeProfileKey, raw);
          if (standard != null) {
            await AccountingService.updateDefaultVatRatePercent(
              standard.ratePercent,
              authorization: this,
              transactionDatabase: sqliteDb,
            );
          }
          if (receiptKey != null) {
            await BusinessSqliteStore.saveKeyJson(sqliteDb, receiptKey, fingerprint);
          }
        },
      );
      if (!changed && !replay) return;
      var committedProfile = next;
      var committedRaw = raw;
      if (replay) {
        final row = await sqliteDb.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: [const Variable<String>(AppStore._storeProfileKey)],
        ).getSingle();
        committedRaw = row.read<String>('value');
        committedProfile = StoreProfile.fromJson(
          jsonDecode(committedRaw) as Map<String, dynamic>,
        );
        _syncChanges
          ..clear()
          ..addAll(await _loadSyncChanges());
        final pending = jsonDecode(await SyncSqliteStore.readSyncQueueJson(sqliteDb))
            as List<dynamic>;
        _syncQueue
          ..clear()
          ..addAll(pending.map((item) => SyncQueueItem.fromJson(
            Map<String, dynamic>.from(item as Map),
          )));
        final sequence = int.tryParse(await SyncSqliteStore.readSyncSequence(sqliteDb));
        if (sequence != null && sequence > _syncSequence) _syncSequence = sequence;
      }
      LocalDatabaseService.publishCommittedStoreProfile(committedRaw);
      _storeProfile = committedProfile;
      AccountingService.configureMoneyPolicy(committedProfile);
      _touchDataRevisions(storeProfile: true);
      AccountingService.notifyCommittedSettingsMutation(notify: changed);
      notifyListeners();
    });
  }

  Future<void> updateDefaultTaxRatePercent(double ratePercent, {String? requestId}) async {
    requirePermission(AppPermission.accountingManage);
    final normalizedRate =
        ratePercent.isFinite ? ratePercent.clamp(0, 100).toDouble() : 0.0;
    final profiles = <TaxProfile>[];
    var replaced = false;
    for (final profile in _storeProfile.taxProfiles) {
      if (profile.id == TaxProfile.standardId) {
        profiles.add(profile.copyWith(
          ratePercent: normalizedRate,
          treatment: TaxTreatment.standard,
          isActive: true,
        ));
        replaced = true;
      } else {
        profiles.add(profile);
      }
    }
    if (!replaced) {
      profiles.insert(
        0,
        TaxProfile.standardZero.copyWith(ratePercent: normalizedRate),
      );
    }
    await _writeTaxConfiguration(
      profiles: profiles,
      requestId: requestId,
      requestedStandardRate: normalizedRate,
      defaultTaxProfileId: _storeProfile.defaultTaxProfileId.trim().isEmpty
          ? TaxProfile.standardId
          : _storeProfile.defaultTaxProfileId,
    );
  }

  void _validateProduct(Product product, {Product? previousProduct}) {
    if (product.name.trim().isEmpty ||
        product.code.trim().isEmpty ||
        product.category.trim().isEmpty) {
      throw ArgumentError('Product name, code, and category are required.');
    }
    if (!product.price.isFinite ||
        !product.cost.isFinite ||
        product.price < 0 ||
        product.cost < 0 ||
        product.lowStockThreshold < 0) {
      throw ArgumentError(
        'Product price, cost, and low stock threshold must be zero or positive.',
      );
    }

    final taxProfileId = product.taxProfileId.trim();
    if (taxProfileId.isNotEmpty &&
        !_storeProfile.taxProfiles.any(
          (profile) => profile.id == taxProfileId && profile.isActive,
        )) {
      throw ArgumentError('Product tax profile is unavailable or inactive.');
    }

    final normalizedCode = product.code.trim().toLowerCase();
    final normalizedBarcode = product.barcode.trim().toLowerCase();
    final previousCode = previousProduct?.code.trim().toLowerCase();
    final previousBarcode = previousProduct?.barcode.trim().toLowerCase();
    final codeChanged =
        previousProduct == null || normalizedCode != previousCode;
    final barcodeChanged =
        previousProduct == null || normalizedBarcode != previousBarcode;

    String? codeOwnerId;
    if (codeChanged) {
      codeOwnerId = _productIdByNormalizedCode[normalizedCode];
    } else {
      codeOwnerId = previousProduct.id;
    }
    String? barcodeOwnerId;
    if (barcodeChanged && normalizedBarcode.isNotEmpty) {
      barcodeOwnerId = _productIdByNormalizedBarcode[normalizedBarcode];
    } else {
      barcodeOwnerId = previousProduct?.id;
    }
    final duplicate = (codeOwnerId != null && codeOwnerId != product.id) ||
        (barcodeOwnerId != null && barcodeOwnerId != product.id);
    if (duplicate) {
      throw ArgumentError('Product code or barcode already exists.');
    }
  }

  String _generateUniqueProductCode({
    String? exceptProductId,
    Set<String>? reservedCodes,
  }) {
    final used = {
      ..._productIdByNormalizedCode.keys.map((value) => value.toUpperCase()),
      ...?reservedCodes,
    };
    var counter = _products.length + 1;
    while (true) {
      final candidate = 'PRD-${counter.toString().padLeft(5, '0')}';
      if (!used.contains(candidate)) return candidate;
      counter++;
    }
  }

  String get _invoiceDevicePrefix {
    final clean =
        _deviceId.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (appIdentity.isHost) return 'H${clean.padRight(4, '0').substring(0, 4)}';
    return 'C${clean.padRight(4, '0').substring(0, 4)}';
  }

  int _invoiceSequenceFromNo(String invoiceNo) {
    final matches = RegExp(r'(\d+)').allMatches(invoiceNo).toList();
    if (matches.isEmpty) return 0;
    return int.tryParse(matches.last.group(1) ?? '') ?? 0;
  }
}
