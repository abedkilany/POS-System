part of 'app_store.dart';

extension _AppStorePersistenceSyncCoreMaintenance on AppStore {
  Future<void> factoryResetLocalDevice({
    bool enforcePermission = true,
    bool preserveAdminUsers = false,
  }) async {
    if (enforcePermission) {
      requirePermission(AppPermission.settingsManage);
      _requireSensitiveActionAuthorization(SensitiveAction.databaseDestructive);
    }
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
      jsonEncode(_appIdentity!.toJson()),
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
    notifyListeners();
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
    final inFlight = _softDeleteCleanupInFlight;
    if (inFlight != null) {
      try {
        await inFlight;
      } catch (_) {
        // A concurrent caller must still get its own attempt after the first
        // cleanup rolls back. The first caller receives its original error.
      }
      return cleanupSoftDeletedRecords(retention: retention);
    }
    final completion = Completer<void>();
    _softDeleteCleanupInFlight = completion.future;
    try {
      return await _cleanupSoftDeletedRecordsOnce(retention: retention);
    } finally {
      completion.complete();
      if (identical(_softDeleteCleanupInFlight, completion.future)) {
        _softDeleteCleanupInFlight = null;
      }
    }
  }

  Future<int> _cleanupSoftDeletedRecordsOnce({
    required Duration retention,
  }) async {
    final cutoff = DateTime.now().subtract(retention);
    bool expired(DateTime? deletedAt) =>
        deletedAt != null && deletedAt.isBefore(cutoff);
    final nextProducts = _products
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('product', item.id) ||
              _isProductReferenced(item.id),
        )
        .toList();
    final nextCustomers = _customers
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              item.id == 'walk_in' ||
              _hasPendingSyncFor('customer', item.id),
        )
        .toList();
    final nextSuppliers = _suppliers
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('supplier', item.id),
        )
        .toList();
    final nextSupplierProductPrices = _supplierProductPrices
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('supplier_product_price', item.id),
        )
        .toList();
    final nextExpenses = _expenses
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('expense', item.id),
        )
        .toList();
    final nextCategories = _categories
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('category', item.id),
        )
        .toList();
    final nextBrands = _brands
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('brand', item.id),
        )
        .toList();
    final nextUnits = _units
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('unit', item.id),
        )
        .toList();
    final nextSales = _sales
        .where(
          (item) =>
              !expired(item.deletedAt) || _hasPendingSyncFor('sale', item.id),
        )
        .toList();
    final nextPurchases = _purchases
        .where(
          (item) =>
              !expired(item.deletedAt) ||
              _hasPendingSyncFor('purchase', item.id),
        )
        .toList();
    var removed = 0;
    final productsChanged = nextProducts.length != _products.length;
    final customersChanged = nextCustomers.length != _customers.length;
    final suppliersChanged = nextSuppliers.length != _suppliers.length;
    final supplierProductPricesChanged =
        nextSupplierProductPrices.length != _supplierProductPrices.length;
    final expensesChanged = nextExpenses.length != _expenses.length;
    final categoriesChanged = nextCategories.length != _categories.length;
    final brandsChanged = nextBrands.length != _brands.length;
    final unitsChanged = nextUnits.length != _units.length;
    final catalogChanged = categoriesChanged || brandsChanged || unitsChanged;
    final salesChanged = nextSales.length != _sales.length;
    final purchasesChanged = nextPurchases.length != _purchases.length;
    removed = _products.length - nextProducts.length;
    removed += _customers.length - nextCustomers.length;
    removed += _suppliers.length - nextSuppliers.length;
    removed += _supplierProductPrices.length - nextSupplierProductPrices.length;
    removed += _expenses.length - nextExpenses.length;
    removed += _categories.length - nextCategories.length;
    removed += _brands.length - nextBrands.length;
    removed += _units.length - nextUnits.length;
    removed += _sales.length - nextSales.length;
    removed += _purchases.length - nextPurchases.length;

    if (removed > 0) {
      final writes = <String, String>{
        if (productsChanged)
          AppStore._productsKey:
              jsonEncode(nextProducts.map((item) => item.toJson()).toList()),
        if (customersChanged)
          AppStore._customersKey:
              jsonEncode(nextCustomers.map((item) => item.toJson()).toList()),
        if (suppliersChanged)
          AppStore._suppliersKey:
              jsonEncode(nextSuppliers.map((item) => item.toJson()).toList()),
        if (supplierProductPricesChanged)
          AppStore._supplierProductPricesKey: jsonEncode(
            nextSupplierProductPrices.map((item) => item.toJson()).toList(),
          ),
        if (expensesChanged)
          AppStore._expensesKey:
              jsonEncode(nextExpenses.map((item) => item.toJson()).toList()),
        if (categoriesChanged)
          AppStore._categoriesKey:
              jsonEncode(nextCategories.map((item) => item.toJson()).toList()),
        if (brandsChanged)
          AppStore._brandsKey:
              jsonEncode(nextBrands.map((item) => item.toJson()).toList()),
        if (unitsChanged)
          AppStore._unitsKey:
              jsonEncode(nextUnits.map((item) => item.toJson()).toList()),
        if (salesChanged)
          AppStore._salesKey:
              jsonEncode(nextSales.map((item) => item.toJson()).toList()),
        if (purchasesChanged)
          AppStore._purchasesKey:
              jsonEncode(nextPurchases.map((item) => item.toJson()).toList()),
      };
      final db = SqliteMigrationManager.database;
      try {
        if (LocalDatabaseService.isSqliteAuthoritative && db != null) {
          await db.transaction(() async {
            for (final entry in writes.entries) {
              await LocalDatabaseService.setString(entry.key, entry.value);
            }
            await LocalDatabaseService.setString(
              AppStore._syncChangesKey,
              jsonEncode(_syncChanges.map((item) => item.toJson()).toList()),
            );
            await LocalDatabaseService.setString(
              AppStore._syncQueueKey,
              jsonEncode(_syncQueue.map((item) => item.toJson()).toList()),
            );
            await LocalDatabaseService.setString(
              AppStore._syncSequenceKey,
              _syncSequence.toString(),
            );
          });
        } else {
          for (final entry in writes.entries) {
            await LocalDatabaseService.setString(entry.key, entry.value);
          }
          await _saveSyncStateOnly();
        }
      } catch (_) {
        rethrow;
      }
      _products
        ..clear()
        ..addAll(nextProducts);
      _customers
        ..clear()
        ..addAll(nextCustomers);
      _suppliers
        ..clear()
        ..addAll(nextSuppliers);
      _supplierProductPrices
        ..clear()
        ..addAll(nextSupplierProductPrices);
      _expenses
        ..clear()
        ..addAll(nextExpenses);
      _categories
        ..clear()
        ..addAll(nextCategories);
      _brands
        ..clear()
        ..addAll(nextBrands);
      _units
        ..clear()
        ..addAll(nextUnits);
      _sales
        ..clear()
        ..addAll(nextSales);
      _purchases
        ..clear()
        ..addAll(nextPurchases);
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


  Future<void> updateStoreProfile(StoreProfile profile) async {
    requirePermission(AppPermission.settingsManage);
    final normalizedProfile = profile.withMergedLogoAssetsFrom(_storeProfile);
    if (LocalDatabaseService.isSqliteAuthoritative &&
        _wants('storeProfile')) {
      final db = SqliteMigrationManager.database;
      if (db == null) throw StateError('Store profile database is unavailable.');
      await _persistBusinessAndSync(
        db,
        entityType: 'store_profile',
        entityId: 'store',
        operation: 'update',
        payload: normalizedProfile.toJson(),
        committedScalarValues: <String, String>{
          AppStore._storeProfileKey: jsonEncode(normalizedProfile.toJson()),
        },
        writeBusiness: () => BusinessSqliteStore.saveKeyJson(
          db,
          AppStore._storeProfileKey,
          jsonEncode(normalizedProfile.toJson()),
        ),
      );
      _storeProfile = normalizedProfile;
      AccountingService.configureMoneyPolicy(_storeProfile);
      _touchDataRevisions(storeProfile: true);
      notifyListeners();
      return;
    }
    if (_wants('storeProfile')) {
      _storeProfile = normalizedProfile;
      AccountingService.configureMoneyPolicy(_storeProfile);
    }
    _recordSyncChange(
      entityType: 'store_profile',
      entityId: 'store',
      operation: 'update',
      payload: normalizedProfile.toJson(),
    );
    await _saveDirty(storeProfile: true, sync: true);
    notifyListeners();
  }

  Future<void> updateTaxConfiguration({
    required List<TaxProfile> profiles,
    required String defaultTaxProfileId,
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
    final activeProfileIds = normalized
        .where((profile) => profile.isActive)
        .map((profile) => profile.id)
        .toSet();
    String orphanedProfileId = '';
    String orphanedProductCode = '';
    final sqliteDb = SqliteMigrationManager.database;
    if (LocalDatabaseService.isSqliteAuthoritative && sqliteDb != null) {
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
    final next = _storeProfile.copyWith(
      taxProfiles: List<TaxProfile>.unmodifiable(normalized),
      defaultTaxProfileId: defaultProfile.id,
      taxConfigurationVersion: 1,
    );
    _storeProfile = next;
    AccountingService.configureMoneyPolicy(next);
    _recordSyncChange(
      entityType: 'store_profile',
      entityId: 'store',
      operation: 'update',
      payload: next.toJson(),
    );
    await _saveDirty(storeProfile: true, sync: true);

    TaxProfile? standard;
    for (final profile in normalized) {
      if (profile.id == TaxProfile.standardId &&
          profile.treatment == TaxTreatment.standard) {
        standard = profile;
        break;
      }
    }
    if (standard != null) {
      await AccountingService.updateDefaultVatRatePercent(
        standard.ratePercent,
        authorization: this,
      );
    }
    notifyListeners();
  }

  Future<void> updateDefaultTaxRatePercent(double ratePercent) async {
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
    await updateTaxConfiguration(
      profiles: profiles,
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
