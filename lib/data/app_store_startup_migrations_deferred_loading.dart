part of 'app_store.dart';

extension _AppStoreStartupMigrationsDeferredLoading on AppStore {
  Future<void> _loadDeferredStartupData() async {
    try {
      await StartupTimingService.measure(
        'app_store.core_deferred_startup',
        () async {
          await Future<void>.delayed(Duration.zero);
          final products = await _loadProductsForStartup();
          _products
            ..clear()
            ..addAll(products);
          await Future<void>.delayed(Duration.zero);

          final customers = await _loadCustomersForStartup();
          _customers
            ..clear()
            ..addAll(customers);
          await Future<void>.delayed(Duration.zero);

          final sales = await _loadSalesForStartup();
          _sales
            ..clear()
            ..addAll(sales);
          await Future<void>.delayed(Duration.zero);

          final saleQuotations = await _loadSaleQuotationsForStartup();
          _saleQuotations
            ..clear()
            ..addAll(saleQuotations);
          await Future<void>.delayed(Duration.zero);

          final deliveryNotes = await _loadDeliveryNotesForStartup();
          _deliveryNotes
            ..clear()
            ..addAll(deliveryNotes);
          await Future<void>.delayed(Duration.zero);

          final billsOfMaterials = await _loadBillsOfMaterialsForStartup();
          _billsOfMaterials
            ..clear()
            ..addAll(billsOfMaterials);
          await Future<void>.delayed(Duration.zero);

          final manufacturingOrders =
              await _loadManufacturingOrdersForStartup();
          _manufacturingOrders
            ..clear()
            ..addAll(manufacturingOrders);
          await Future<void>.delayed(Duration.zero);

          final suppliers = await _loadSuppliersForStartup();
          _suppliers
            ..clear()
            ..addAll(suppliers);
          await Future<void>.delayed(Duration.zero);

          final supplierProductPrices =
              await _loadSupplierProductPricesForStartup();
          _supplierProductPrices
            ..clear()
            ..addAll(supplierProductPrices);
          await Future<void>.delayed(Duration.zero);

          final priceLists = await _loadPriceListsForStartup();
          _priceLists
            ..clear()
            ..addAll(priceLists);
          await Future<void>.delayed(Duration.zero);

          final productPrices = await _loadProductPricesForStartup();
          _productPrices
            ..clear()
            ..addAll(productPrices);
          await Future<void>.delayed(Duration.zero);

          final productPriceOverrides =
              await _loadProductPriceOverridesForStartup();
          _productPriceOverrides
            ..clear()
            ..addAll(productPriceOverrides);
          await Future<void>.delayed(Duration.zero);

          final productCosts = await _loadProductCostsForStartup();
          _productCosts
            ..clear()
            ..addAll(productCosts);
          _rebuildProductPricingLookupCaches();
          await Future<void>.delayed(Duration.zero);

          final costingMethodHistory =
              await _loadCostingMethodHistoryForStartup();
          _costingMethodHistory
            ..clear()
            ..addAll(costingMethodHistory);
          await Future<void>.delayed(Duration.zero);

          final inventoryCostLayers =
              await _loadInventoryCostLayersForStartup();
          _inventoryCostLayers
            ..clear()
            ..addAll(inventoryCostLayers);
          _rebuildInventoryCostLayerLookupCache();
          _inventoryCostingMethod = _runtimeInventoryCostingMethod(
            InventoryCostingMethodJson.fromCode(
              LocalDatabaseService.getString(
                  AppStore._inventoryCostingMethodKey),
            ),
          );
          await Future<void>.delayed(Duration.zero);

          final expenses = await _loadExpensesForStartup();
          _expenses
            ..clear()
            ..addAll(expenses);
          await Future<void>.delayed(Duration.zero);

          final purchases = await _loadPurchasesForStartup();
          _purchases
            ..clear()
            ..addAll(purchases);
          await _backfillPostedDocumentSnapshotsIfNeeded();
          await Future<void>.delayed(Duration.zero);

          final stockMovements = await _loadStockMovementsForStartup();
          _stockMovements
            ..clear()
            ..addAll(stockMovements);
          await Future<void>.delayed(Duration.zero);

          final inventoryCounts = await _loadInventoryCountsForStartup();
          _inventoryCounts
            ..clear()
            ..addAll(inventoryCounts);
          await Future<void>.delayed(Duration.zero);

          final warehouses = await _loadWarehousesForStartup();
          _warehouses
            ..clear()
            ..addAll(warehouses);
          await Future<void>.delayed(Duration.zero);

          _ensureDefaultPriceLists();
          _ensureDefaultProductPriceEntries();
          _ensureProductCostEntries();
          _ensureCostingMethodHistory();
          _ensureDefaultWarehouse();

          _normalizeCustomers();
          _ensureCatalogDefaults();
          _rebuildMutableEntityIndexes();
          _touchPurchasesData();
          _touchExpensesData();
          _invoiceCounter = _loadInvoiceCounter();
          _purchaseCounter = _loadPurchaseCounter();
          notifyListeners();
        },
        category: 'app_store',
      );
    } catch (error, stackTrace) {
      debugPrint('Deferred startup data load failed: $error');
      debugPrint('$stackTrace');
    }
  }

  Future<void> _loadLedgerDeferredStartupData() async {
    try {
      await StartupTimingService.measure(
        'app_store.ledger_deferred_startup',
        () async {
          await Future<void>.delayed(Duration.zero);
          final accountTransactions =
              await _loadAccountTransactionsForStartup();
          _accountTransactions
            ..clear()
            ..addAll(accountTransactions);
          _invalidateAccountLedgerCache();
          _touchDataRevisions(accountTransactions: true);
          notifyListeners();
        },
        category: 'app_store',
      );
    } catch (error, stackTrace) {
      debugPrint('Ledger startup data load failed: $error');
      debugPrint('$stackTrace');
    }
  }

  Future<void> _loadSyncDeferredStartupData() async {
    try {
      await StartupTimingService.measure(
        'app_store.sync_deferred_startup',
        () async {
          if (!LocalDatabaseService.isInMemoryStoreForTesting) {
            await Future<void>.delayed(Duration.zero);
          }
          final syncChanges = await _decodeDeferredList<SyncChange>(
            AppStore._syncChangesKey,
            SyncChange.fromJson,
            batchSize: 100,
          );
          _syncChanges
            ..clear()
            ..addAll(syncChanges);
          if (!LocalDatabaseService.isInMemoryStoreForTesting) {
            await Future<void>.delayed(Duration.zero);
          }

          final syncQueue = await _decodeDeferredList<SyncQueueItem>(
            AppStore._syncQueueKey,
            SyncQueueItem.fromJson,
            batchSize: 100,
          );
          _syncQueue
            ..clear()
            ..addAll(syncQueue);
          await _reconcileUnsyncedChangesWithQueue();
          notifyListeners();
        },
        category: 'app_store',
      );
    } catch (error, stackTrace) {
      debugPrint('Sync startup data load failed: $error');
      debugPrint('$stackTrace');
    }
  }

  Future<void> refreshAccountTransactionsFromSqlite() async {
    await refreshAfterDatabaseChange(AppStore._accountTransactionsKey);
  }

  Future<void> refreshSalesProductData() async {
    await refreshAfterDatabaseChange(AppStore._productsKey);
    await refreshAfterDatabaseChange(AppStore._priceListsKey);
    await refreshAfterDatabaseChange(AppStore._productPricesKey);
    await refreshAfterDatabaseChange(AppStore._productPriceOverridesKey);
  }

  /// SQL scripts are not restricted to the currently selected admin key.
  /// Route verified table targets, including dependent child tables, to the
  /// corresponding cached runtime projections. Other SQL-backed readers
  /// receive a revision notification without a disruptive full-store reload.
  Future<void> refreshAfterCommittedSqlWrite(
      Set<String> affectedTables, Set<String> affectedScalarKeys) async {
    if (affectedTables.isEmpty) return;
    const projections = <String, String>{
      'products': AppStore._productsKey,
      'product_sale_units': AppStore._productsKey,
      'product_purchase_units': AppStore._productsKey,
      'warehouse_inventory': AppStore._productsKey,
      'customers': AppStore._customersKey,
      'sales': AppStore._salesKey,
      'sale_items': AppStore._salesKey,
      'sale_item_cost_layer_consumptions': AppStore._salesKey,
      'sale_item_batch_allocations': AppStore._salesKey,
      'sale_quotations': AppStore._saleQuotationsKey,
      'sale_quotation_items': AppStore._saleQuotationsKey,
      'delivery_notes': AppStore._deliveryNotesKey,
      'delivery_note_items': AppStore._deliveryNotesKey,
      'bill_of_materials': AppStore._billsOfMaterialsKey,
      'bill_of_materials_lines': AppStore._billsOfMaterialsKey,
      'manufacturing_orders': AppStore._manufacturingOrdersKey,
      'suppliers': AppStore._suppliersKey,
      'supplier_product_prices': AppStore._supplierProductPricesKey,
      'price_lists': AppStore._priceListsKey,
      'product_prices': AppStore._productPricesKey,
      'product_price_overrides': AppStore._productPriceOverridesKey,
      'product_costs': AppStore._productCostsKey,
      'costing_method_history': AppStore._costingMethodHistoryKey,
      'inventory_cost_layers': AppStore._inventoryCostLayersKey,
      'expenses': AppStore._expensesKey,
      'purchases': AppStore._purchasesKey,
      'purchase_items': AppStore._purchasesKey,
      'purchase_item_batch_allocations': AppStore._purchasesKey,
      'stock_movements': AppStore._stockMovementsKey,
      'inventory_counts': AppStore._inventoryCountsKey,
      'inventory_count_lines': AppStore._inventoryCountsKey,
      'warehouses': AppStore._warehousesKey,
      'account_transactions': AppStore._accountTransactionsKey,
      'catalog_categories': AppStore._categoriesKey,
      'catalog_brands': AppStore._brandsKey,
      'catalog_units': AppStore._unitsKey,
      'user_roles': AppStore._rolesKey,
      'app_users': AppStore._usersKey,
      'sync_events': AppStore._syncChangesKey,
      'pending_sync_changes': AppStore._syncChangesKey,
      'sync_queue': AppStore._syncQueueKey,
      'product_price_history': AppStore._productPriceHistoryKey,
      'warehouse_transfer_orders': BusinessSqliteStore.warehouseTransferOrdersKey,
    };
    final keys = <String>{
      ...affectedScalarKeys,
      for (final table in affectedTables)
        if (projections[table] != null) projections[table]!,
    };
    final db = SqliteMigrationManager.database;
    void verifyRefreshScope(String key) {
      if (db == null || !identical(db, SqliteMigrationManager.database)) {
        throw StateError('Committed SQL refresh database scope changed.');
      }
      final securityKeys = {AppStore._rolesKey, AppStore._usersKey,
        AppStore._activeUserKey, AppStore._rememberLoginKey};
      if (_sqliteDirtyBusinessRows[key]?.isNotEmpty == true ||
          (securityKeys.contains(key) && securityKeys.any(
              (item) => _sqliteDirtyBusinessRows[item]?.isNotEmpty == true)) ||
          (key == AppStore._syncChangesKey && _sqliteDirtySyncChanges.isNotEmpty) ||
          (key == AppStore._syncQueueKey && _sqliteDirtySyncQueue.isNotEmpty) ||
          (key == AppStore._syncSequenceKey &&
              (_sqliteDirtySyncChanges.isNotEmpty || _sqliteDirtySyncQueue.isNotEmpty))) {
        throw StateError('Committed SQL refresh conflicts with pending writes: $key');
      }
    }
    for (final key in keys) {
      verifyRefreshScope(key);
    }
    await LocalDatabaseService.refreshSqliteMirrorAfterCommittedWrite(keys);
    for (final key in keys) {
      verifyRefreshScope(key);
      await refreshAfterDatabaseChange(key,
          allowFullReload: false, beforeReplace: () => verifyRefreshScope(key));
    }
    notifyListeners();
  }

  Future<void> refreshAfterDatabaseChange(String key, {
    bool allowFullReload = true,
    void Function()? beforeReplace,
  }) async {
    Future<void> replaceList<T>(List<T> target, FutureOr<List<T>> source) async {
      final loaded = await source;
      beforeReplace?.call();
      target
        ..clear()
        ..addAll(loaded);
    }
    try {
      beforeReplace?.call();
      switch (key) {
        case AppStore._appIdentityKey:
          _appIdentity = _loadOrCreateAppIdentity();
          break;

        case AppStore._storeProfileKey:
          _storeProfile = _loadStoreProfile();
          AccountingService.configureMoneyPolicy(_storeProfile);
          _touchDataRevisions(storeProfile: true);
          break;

        case AppStore._productsKey:
          await replaceList(_products, _loadProductsForStartup());
          _ensureCatalogDefaults();
          _touchDataRevisions(products: true);
          break;

        case AppStore._customersKey:
          await replaceList(_customers, _loadCustomersForStartup());
          _normalizeCustomers();
          _touchDataRevisions(customers: true);
          break;

        case AppStore._salesKey:
          await replaceList(_sales, _loadSalesForStartup());
          _invoiceCounter = _loadInvoiceCounter();
          _touchDataRevisions(sales: true);
          break;

        case AppStore._saleQuotationsKey:
          await replaceList(_saleQuotations, _loadSaleQuotationsForStartup());
          break;

        case AppStore._deliveryNotesKey:
          await replaceList(_deliveryNotes, _loadDeliveryNotesForStartup());
          _touchDataRevisions(deliveryNotes: true);
          break;

        case AppStore._billsOfMaterialsKey:
          await replaceList(_billsOfMaterials, _loadBillsOfMaterialsForStartup());
          break;

        case AppStore._manufacturingOrdersKey:
          await replaceList(_manufacturingOrders, _loadManufacturingOrdersForStartup());
          break;

        case AppStore._suppliersKey:
          await replaceList(_suppliers, _loadSuppliersForStartup());
          _touchDataRevisions(suppliers: true);
          break;

        case AppStore._supplierProductPricesKey:
          await replaceList(_supplierProductPrices, _loadSupplierProductPricesForStartup());
          _touchDataRevisions(supplierProductPrices: true);
          break;

        case AppStore._priceListsKey:
          await replaceList(_priceLists, _loadPriceListsForStartup());
          _ensureDefaultPriceLists();
          _rebuildProductPricingLookupCaches();
          _touchDataRevisions(products: true);
          break;

        case AppStore._productPricesKey:
          await replaceList(_productPrices, _loadProductPricesForStartup());
          _ensureDefaultProductPriceEntries();
          _rebuildProductPricingLookupCaches();
          _touchDataRevisions(products: true);
          break;

        case AppStore._productPriceOverridesKey:
          await replaceList(_productPriceOverrides, _loadProductPriceOverridesForStartup());
          _rebuildProductPricingLookupCaches();
          _touchDataRevisions(products: true);
          break;

        case AppStore._productCostsKey:
          await replaceList(_productCosts, _loadProductCostsForStartup());
          _rebuildProductPricingLookupCaches();
          _touchDataRevisions(products: true);
          break;

        case AppStore._costingMethodHistoryKey:
          await replaceList(_costingMethodHistory, _loadCostingMethodHistoryForStartup());
          _touchDataRevisions(products: true);
          break;

        case AppStore._inventoryCostLayersKey:
          await replaceList(_inventoryCostLayers, _loadInventoryCostLayersForStartup());
          _rebuildInventoryCostLayerLookupCache();
          _touchDataRevisions(products: true);
          break;

        case AppStore._expensesKey:
          await replaceList(_expenses, _loadExpensesForStartup());
          _rebuildExpenseIndexes();
          _touchExpensesData();
          break;

        case AppStore._purchasesKey:
          await replaceList(_purchases, _loadPurchasesForStartup());
          _rebuildPurchaseIndexes();
          _touchPurchasesData();
          _purchaseCounter = _loadPurchaseCounter();
          break;

        case AppStore._stockMovementsKey:
          await replaceList(_stockMovements, _loadStockMovementsForStartup());
          _touchDataRevisions(stockMovements: true);
          break;

        case AppStore._inventoryCountsKey:
          await replaceList(_inventoryCounts, _loadInventoryCountsForStartup());
          _touchDataRevisions(inventoryCounts: true);
          break;

        case AppStore._warehousesKey:
          await replaceList(_warehouses, _loadWarehousesForStartup());
          _ensureDefaultWarehouse();
          _touchDataRevisions(warehouses: true);
          break;

        case AppStore._accountTransactionsKey:
          await replaceList(_accountTransactions, _loadAccountTransactionsForStartup());
          _invalidateAccountLedgerCache();
          _touchDataRevisions(accountTransactions: true);
          break;

        case AppStore._categoriesKey:
          await replaceList(_categories, _loadCatalogItemsForStartup(AppStore._categoriesKey));
          _ensureCatalogDefaults();
          _touchDataRevisions(products: true);
          break;

        case AppStore._brandsKey:
          await replaceList(_brands, _loadCatalogItemsForStartup(AppStore._brandsKey));
          _ensureCatalogDefaults();
          _touchDataRevisions(products: true);
          break;

        case AppStore._unitsKey:
          await replaceList(_units, _loadCatalogItemsForStartup(AppStore._unitsKey));
          _ensureCatalogDefaults();
          _touchDataRevisions(products: true);
          break;

        case AppStore._rolesKey:
        case AppStore._usersKey:
        case AppStore._activeUserKey:
        case AppStore._rememberLoginKey:
          await replaceList(_roles, _loadRoles());
          await replaceList(_users, _loadUsers());
          _rememberLogin =
              LocalDatabaseService.getString(AppStore._rememberLoginKey) ==
                  'true';
          _activeUser = null;
          _restoreActiveUser();
          break;

        case AppStore._syncChangesKey:
          await replaceList(_syncChanges, _loadSyncChanges());
          _syncSequence = _loadSyncSequence();
          break;

        case AppStore._syncQueueKey:
          _syncQueue
            ..clear()
            ..addAll(_loadSyncQueue());
          break;

        case AppStore._invoiceCounterKey:
          _invoiceCounter = _loadInvoiceCounter();
          break;

        case AppStore._purchaseCounterKey:
          _purchaseCounter = _loadPurchaseCounter();
          break;

        case AppStore._syncSequenceKey:
          _syncSequence = _loadSyncSequence();
          break;

        case AppStore._inventoryCostingMethodKey:
          _inventoryCostingMethod = _runtimeInventoryCostingMethod(
            InventoryCostingMethodJson.fromCode(
              LocalDatabaseService.getString(AppStore._inventoryCostingMethodKey),
            ),
          );
          _touchDataRevisions(products: true);
          break;

        default:
          if (allowFullReload) await reloadAllAfterDatabaseChange();
          return;
      }

      _rebuildMutableEntityIndexes();
      _rebuildProductPricingLookupCaches();
      _invalidateDerivedDataCaches();
      notifyListeners();
    } catch (error, stackTrace) {
      debugPrint('Database admin refresh failed for $key: $error');
      debugPrint('$stackTrace');
      if (!allowFullReload) rethrow;
      await reloadAllAfterDatabaseChange();
    }
  }

  Future<void> reloadAllAfterDatabaseChange() async {
    final sessionBeforeReload = _activeUser;
    _appIdentity = _loadOrCreateAppIdentity();
    _storeProfile = _loadStoreProfile();
    AccountingService.configureMoneyPolicy(_storeProfile);
    _products
      ..clear()
      ..addAll(await _loadProductsForStartup());
    _customers
      ..clear()
      ..addAll(await _loadCustomersForStartup());
    _sales
      ..clear()
      ..addAll(await _loadSalesForStartup());
    _saleQuotations
      ..clear()
      ..addAll(await _loadSaleQuotationsForStartup());
    _deliveryNotes
      ..clear()
      ..addAll(await _loadDeliveryNotesForStartup());
    _billsOfMaterials
      ..clear()
      ..addAll(await _loadBillsOfMaterialsForStartup());
    _manufacturingOrders
      ..clear()
      ..addAll(await _loadManufacturingOrdersForStartup());
    _suppliers
      ..clear()
      ..addAll(await _loadSuppliersForStartup());
    _supplierProductPrices
      ..clear()
      ..addAll(await _loadSupplierProductPricesForStartup());
    _expenses
      ..clear()
      ..addAll(await _loadExpensesForStartup());
    _purchases
      ..clear()
      ..addAll(await _loadPurchasesForStartup());
    _stockMovements
      ..clear()
      ..addAll(await _loadStockMovementsForStartup());
    _inventoryCounts
      ..clear()
      ..addAll(await _loadInventoryCountsForStartup());
    _warehouses
      ..clear()
      ..addAll(await _loadWarehousesForStartup());
    _priceLists
      ..clear()
      ..addAll(await _loadPriceListsForStartup());
    _productPrices
      ..clear()
      ..addAll(await _loadProductPricesForStartup());
    _productPriceOverrides
      ..clear()
      ..addAll(await _loadProductPriceOverridesForStartup());
    _productCosts
      ..clear()
      ..addAll(await _loadProductCostsForStartup());
    _costingMethodHistory
      ..clear()
      ..addAll(await _loadCostingMethodHistoryForStartup());
    _inventoryCostLayers
      ..clear()
      ..addAll(await _loadInventoryCostLayersForStartup());
    _rebuildInventoryCostLayerLookupCache();
    _accountTransactions
      ..clear()
      ..addAll(await _loadAccountTransactionsForStartup());
    _categories
      ..clear()
      ..addAll(await _loadCatalogItemsForStartup(AppStore._categoriesKey));
    _brands
      ..clear()
      ..addAll(await _loadCatalogItemsForStartup(AppStore._brandsKey));
    _units
      ..clear()
      ..addAll(await _loadCatalogItemsForStartup(AppStore._unitsKey));
    _roles
      ..clear()
      ..addAll(await _loadRoles());
    _users
      ..clear()
      ..addAll(await _loadUsers());
    _syncChanges
      ..clear()
      ..addAll(await _loadSyncChanges());
    _syncQueue
      ..clear()
      ..addAll(_loadSyncQueue());
    await _reconcileUnsyncedChangesWithQueue();

    _rememberLogin =
        LocalDatabaseService.getString(AppStore._rememberLoginKey) == 'true';
    _activeUser = null;
    _restoreActiveUser();
    if (_activeUser == null && sessionBeforeReload != null) {
      for (final user in _users) {
        if (user.id == sessionBeforeReload.id && user.isActive) {
          _activeUser = user;
          break;
        }
      }
    }
    _normalizeCustomers();
    _ensureCatalogDefaults();
    _ensureDefaultWarehouse();
    _invoiceCounter = _loadInvoiceCounter();
    _purchaseCounter = _loadPurchaseCounter();
    _syncSequence = _loadSyncSequence();
    _rebuildMutableEntityIndexes();
    _rebuildProductPricingLookupCaches();
    _touchDataRevisions(
      products: true,
      customers: true,
      sales: true,
      deliveryNotes: true,
      suppliers: true,
      supplierProductPrices: true,
      expenses: true,
      purchases: true,
      stockMovements: true,
      inventoryCounts: true,
      warehouses: true,
      accountTransactions: true,
      storeProfile: true,
    );
    _invalidateAccountLedgerCache();
    _invalidateDerivedDataCaches();
    notifyListeners();
  }

  Future<void> _ensureDeviceId() async {
    final existing = LocalDatabaseService.getString(AppStore._deviceIdKey);
    if (existing != null && existing.trim().isNotEmpty) {
      _deviceId = _normalizeGeneratedId(existing.trim(), fallbackPrefix: 'DV');
      if (_deviceId != existing.trim()) {
        await LocalDatabaseService.setString(AppStore._deviceIdKey, _deviceId);
      }
      return;
    }
    _deviceId = _generatePrefixedId('DV');
    await LocalDatabaseService.setString(AppStore._deviceIdKey, _deviceId);
  }

  String _generatePrefixedId(String prefix) {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final body = List<String>.generate(
      6,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
    return '${prefix.toUpperCase()}-$body';
  }

  String _normalizeGeneratedId(String value, {required String fallbackPrefix}) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return _generatePrefixedId(fallbackPrefix);
    final parts = trimmed.split('-');
    if (parts.length == 2) {
      final rawPrefix = parts.first.toUpperCase();
      final prefix = rawPrefix == 'DEV' || rawPrefix == 'Dev'.toUpperCase()
          ? 'DV'
          : rawPrefix;
      final body = parts.last.toUpperCase();
      return '$prefix-$body';
    }
    return trimmed.toUpperCase();
  }
}
