part of 'app_store.dart';

extension _AppStoreCatalogPartiesExpensesCatalogParties on AppStore {

  Future<void> deleteCustomer(String id) async {
    if (LocalDatabaseService.isSqliteAuthoritative &&
        SqliteMigrationManager.database != null) {
      await _serializeSyncMaintenance(() async {
        requirePermission(AppPermission.customersManage);
        final db = SqliteMigrationManager.database!;
        final actor = _activeUser?.id ?? '';
        final identity = appIdentity;
        var deletedCustomer = await BusinessSqliteStore.readCustomers(db)
            .then((customers) => customers.where((item) => item.id == id).firstOrNull);
        if (deletedCustomer == null) return;
        if (deletedCustomer.id == AppStore.walkInCustomerId ||
            deletedCustomer.name.trim().toLowerCase() ==
                AppStore.walkInCustomerName.toLowerCase()) {
          return;
        }
        if (!deletedCustomer.isDeleted) {
          final now = DateTime.now();
          final changed = await _persistBusinessAndSync(
            db,
            entityType: 'customer',
            entityId: id,
            operation: 'delete',
            payload: const <String, dynamic>{},
            preparePayload: () async {
              requirePermission(AppPermission.customersManage);
              if ((_activeUser?.id ?? '') != actor ||
                  appIdentity.storeId != identity.storeId ||
                  appIdentity.branchId != identity.branchId ||
                  appIdentity.deviceId != identity.deviceId) {
                throw StateError('Customer delete session changed.');
              }
              final current = (await BusinessSqliteStore.readCustomers(db))
                  .where((item) => item.id == id)
                  .firstOrNull;
              if (current == null || current.isDeleted) return null;
              deletedCustomer = _withSyncMeta<Customer>(
                current.copyWith(deletedAt: now),
                now,
                clearDeletedAt: false,
              );
              return deletedCustomer!.toJson();
            },
            writeBusiness: () async {
              await BusinessSqliteStore.upsertEntityPayloads(
                db,
                AppStore._customersKey,
                <Map<String, dynamic>>[deletedCustomer!.toJson()],
              );
            },
          );
          if (!changed) {
            deletedCustomer = (await BusinessSqliteStore.readCustomers(db))
                .where((item) => item.id == id)
                .firstOrNull;
          }
        }
        if (deletedCustomer == null) return;
        final index = _customerIndexById[id];
        if (index != null) {
          final previous = _customers[index];
          _customers[index] = deletedCustomer!;
          _indexCustomerAt(index, deletedCustomer!, previousCustomer: previous);
        }
        unawaited(
          AppLogger.info(
            area: 'customers',
            action: 'delete_customer',
            message: 'Customer deleted successfully.',
            details: 'customerId=$id',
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
        notifyListeners();
      });
      return;
    }
    requirePermission(AppPermission.customersManage);
    final index = _customerIndexById[id];
    if (index == null) return;
    final previousCustomer = _customers[index];
    final customer = previousCustomer;
    final isWalkIn = customer.id == AppStore.walkInCustomerId ||
        customer.name.trim().toLowerCase() ==
            AppStore.walkInCustomerName.toLowerCase();
    if (isWalkIn) return;
    final now = DateTime.now();
    final deletedCustomer = _withSyncMeta<Customer>(
      previousCustomer.copyWith(deletedAt: now),
      now,
      clearDeletedAt: false,
    );
    _customers[index] = deletedCustomer;
    _recordSyncChange(
      entityType: 'customer',
      entityId: id,
      operation: 'delete',
      payload: deletedCustomer.toJson(),
    );
    _indexCustomerAt(
      index,
      deletedCustomer,
      previousCustomer: previousCustomer,
    );
    await _saveDirty(customers: true, sync: true);
    unawaited(
      AppLogger.info(
        area: 'customers',
        action: 'delete_customer',
        message: 'Customer deleted successfully.',
        details: 'customerId=$id',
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
        entityType: 'customer',
        entityId: id,
        action: 'delete',
        summary: 'Customer deleted',
        details: jsonEncode(_customers[index].toJson()),
        userId: _activeUser?.id ?? '',
        userName: _actorName(),
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        deviceId: _deviceId,
        sourceModule: 'customers',
        isImportant: true,
      ),
    );
    notifyListeners();
  }

  Future<void> addOrUpdateSupplier(Supplier supplier, {String? requestId}) =>
      _serializeDraftBusinessMutation(() async {
    final section = 'supplier.addOrUpdate';
    requirePermission(AppPermission.suppliersManage);
    if (supplier.name.trim().isEmpty) {
      throw ArgumentError('Supplier name is required.');
    }
    final db = LocalDatabaseService.isSqliteAuthoritative
        ? SqliteMigrationManager.database
        : null;
    if (db != null) {
      await _persistSupplierEdit(db, supplier, requestId);
      return;
    }
    if (requestId != null) {
      throw StateError('Durable supplier replay requires SQLite.');
    }
    final normalizedName = supplier.name.trim().toLowerCase();
    final duplicateId = _supplierIdByNormalizedName[normalizedName];
    final duplicate = duplicateId != null && duplicateId != supplier.id;
    if (duplicate) {
      throw ArgumentError(
        'Supplier name already exists on this device. Sync duplicates will be reported as conflicts.',
      );
    }
    final now = DateTime.now();
    final cleanedSupplier = supplier.copyWith(name: supplier.name.trim());
    final index = _supplierIndexById[cleanedSupplier.id];
    final isCreate = index == null;
    if (index != null) {
      final existing = _suppliers[index];
      final hasSameBusinessFields =
          existing.name == cleanedSupplier.name &&
          existing.nameEn == cleanedSupplier.nameEn &&
          existing.nameAr == cleanedSupplier.nameAr &&
          existing.phone == cleanedSupplier.phone &&
          existing.address == cleanedSupplier.address &&
          existing.notes == cleanedSupplier.notes &&
          existing.deletedAt == null;
      if (hasSameBusinessFields) return;
    }
    final syncedSupplier = _withSyncMeta<Supplier>(
      cleanedSupplier,
      now,
      isCreate: isCreate,
    );
    if (isCreate) {
      _suppliers.add(syncedSupplier);
      _indexSupplierAt(_suppliers.length - 1, syncedSupplier);
    } else {
      final existingIndex = index;
      final previousSupplier = _suppliers[existingIndex];
      _suppliers[existingIndex] = syncedSupplier;
      _indexSupplierAt(
        existingIndex,
        syncedSupplier,
        previousSupplier: previousSupplier,
      );
    }
    _traceSync(section, 'record_sync_change', () {
      _recordSyncChange(
        entityType: 'supplier',
        entityId: syncedSupplier.id,
        operation: isCreate ? 'create' : 'update',
        payload: syncedSupplier.toJson(),
      );
    }, metadata: <String, Object?>{
      'supplierId': syncedSupplier.id,
      'isCreate': isCreate
    });
    await _traceAsync(
        section, 'save_dirty', () => _saveDirty(suppliers: true, sync: true),
        metadata: <String, Object?>{
          'supplierId': syncedSupplier.id,
          'isCreate': isCreate
        });
    unawaited(
      AppLogger.info(
        area: 'suppliers',
        action: isCreate ? 'create_supplier' : 'update_supplier',
        message: isCreate
            ? 'Supplier created successfully.'
            : 'Supplier updated successfully.',
        details: 'supplierId=${syncedSupplier.id} name=${syncedSupplier.name}',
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
        entityType: 'supplier',
        entityId: syncedSupplier.id,
        action: isCreate ? 'create' : 'update',
        summary: isCreate ? 'Supplier created' : 'Supplier updated',
        details: jsonEncode(syncedSupplier.toJson()),
        userId: _activeUser?.id ?? '',
        userName: _actorName(),
        storeId: appIdentity.storeId,
        branchId: appIdentity.branchId,
        sessionId: _deviceId,
        traceId: _deviceId,
        deviceId: _deviceId,
        sourceModule: 'suppliers',
        isImportant: true,
      ),
    );
    notifyListeners();
  });


  Future<void> _persistSupplierEdit(
    VentioDriftDatabase db,
    Supplier supplier,
    String? requestId,
  ) async {
    final identity = appIdentity;
    final actor = _activeUser?.id ?? '';
    final draft = supplier.copyWith(name: supplier.name.trim());
    final requestKey = _createIntentKey('supplier_save:${identity.branchId}', requestId);
    final fingerprint = _createIntentFingerprint([
      draft.id, draft.name, draft.nameEn, draft.nameAr,
      draft.phone, draft.address, draft.notes,
    ]);
    late Supplier committed;
    var isCreate = false;
    var replayed = false;
    final now = DateTime.now();
    final changed = await _persistBusinessAndSync(
      db,
      entityType: 'supplier',
      entityId: draft.id,
      operation: 'update',
      resolveOperation: () => isCreate ? 'create' : 'update',
      payload: const {},
      preparePayload: () async {
        requirePermission(AppPermission.suppliersManage);
        if ((_activeUser?.id ?? '') != actor ||
            appIdentity.storeId != identity.storeId ||
            appIdentity.branchId != identity.branchId ||
            appIdentity.deviceId != identity.deviceId) {
          throw StateError('Supplier save session changed.');
        }
        if (await _isCommittedCreateIntent(db, requestKey, fingerprint)) {
          replayed = true;
          return null;
        }
        final current = await BusinessSqliteStore.readSupplierById(db, draft.id);
        final duplicateId = _supplierIdByNormalizedName[draft.name.toLowerCase()];
        final duplicateRow = await db.customSelect(
          "SELECT id FROM suppliers WHERE id <> ? AND deleted_at = '' "
          'AND lower(trim(name)) = ? LIMIT 1',
          variables: [Variable<String>(draft.id), Variable<String>(draft.name.toLowerCase())],
        ).getSingleOrNull();
        if ((duplicateId != null && duplicateId != draft.id) || duplicateRow != null) {
          throw ArgumentError(
            'Supplier name already exists on this device. Sync duplicates will be reported as conflicts.',
          );
        }
        if (current != null &&
            !current.isDeleted &&
            current.name == draft.name &&
            current.nameEn == draft.nameEn &&
            current.nameAr == draft.nameAr &&
            current.phone == draft.phone &&
            current.address == draft.address &&
            current.notes == draft.notes) {
          if (requestKey != null) await _saveCreateIntent(db, requestKey, fingerprint);
          return null;
        }
        isCreate = current == null;
        committed = draft.copyWith(
          createdAt: current?.createdAt ?? now,
          updatedAt: now,
          deviceId: identity.deviceId,
          syncStatus: 'pending',
          storeId: identity.storeId,
          branchId: identity.branchId,
          version: current == null ? draft.version : current.version + 1,
          lastModifiedByDeviceId: identity.deviceId,
          clearDeletedAt: true,
        );
        return {
          ...committed.toJson(),
          if (requestId != null) 'supplierSaveRequestId': requestId,
        };
      },
      writeBusiness: () async {
        await BusinessSqliteStore.upsertEntityPayload(
          db, BusinessSqliteStore.suppliersKey, committed.toJson(),
        );
        if (requestKey != null) await _saveCreateIntent(db, requestKey, fingerprint);
        await AuditLogger.record(
          transactionDatabase: db,
          entityType: 'supplier',
          entityId: committed.id,
          action: isCreate ? 'create' : 'update',
          summary: isCreate ? 'Supplier created' : 'Supplier updated',
          details: jsonEncode(committed.toJson()),
          userId: actor,
          userName: _actorName(),
          storeId: identity.storeId,
          branchId: identity.branchId,
          sessionId: identity.deviceId,
          traceId: requestId ?? identity.deviceId,
          deviceId: identity.deviceId,
          sourceModule: 'suppliers',
          isImportant: true,
        );
      },
    );

    if (replayed) {
      // Lost acknowledgements may leave the in-memory store behind SQLite.
      // Reload the committed row and event views without writing them again.
      final current = await BusinessSqliteStore.readSupplierById(db, draft.id);
      if (current != null) _publishCommittedSupplier(current);
      _syncChanges
        ..clear()
        ..addAll(await _loadSyncChanges());
      final queue = jsonDecode(await SyncSqliteStore.readSyncQueueJson(db)) as List<dynamic>;
      _syncQueue
        ..clear()
        ..addAll(queue.map((item) => SyncQueueItem.fromJson(
          Map<String, dynamic>.from(item as Map),
        )));
      final sequence = int.tryParse(await SyncSqliteStore.readSyncSequence(db));
      if (sequence != null && sequence > _syncSequence) _syncSequence = sequence;
      notifyListeners();
      return;
    }
    if (!changed) return;
    _publishCommittedSupplier(committed);
    final event = _syncChanges.lastWhere((change) =>
        change.entityType == 'supplier' &&
        change.entityId == committed.id &&
        change.payload['version'] == committed.version &&
        change.payload['supplierSaveRequestId'] == requestId);
    SyncDiagnosticsLog.add('[SUPPLIER_SAVE] ${SyncDiagnosticsLog.summarizeChange(event)}');
    unawaited(AppLogger.info(
      area: 'suppliers',
      action: isCreate ? 'create_supplier' : 'update_supplier',
      message: isCreate ? 'Supplier created successfully.' : 'Supplier updated successfully.',
      details: 'supplierId=${committed.id}',
      userId: actor,
      storeId: identity.storeId,
      branchId: identity.branchId,
      sessionId: identity.deviceId,
      traceId: requestId ?? identity.deviceId,
      devicePlatform: identity.platform.name,
      deviceModel: identity.deviceName.isNotEmpty ? identity.deviceName : identity.deviceId,
      isImportant: true,
    ));
    notifyListeners();
  }

  void _publishCommittedSupplier(Supplier supplier) {
    final index = _supplierIndexById[supplier.id];
    if (index == null) {
      _suppliers.add(supplier);
      _indexSupplierAt(_suppliers.length - 1, supplier);
    } else {
      final previous = _suppliers[index];
      _suppliers[index] = supplier;
      _indexSupplierAt(index, supplier, previousSupplier: previous);
    }
    _touchDataRevisions(suppliers: true);
  }

  Future<void> deleteSupplier(String id) async {
    requirePermission(AppPermission.suppliersManage);
    final index = _supplierIndexById[id];
    if (index == null) return;
    final now = DateTime.now();
    final previousSupplier = _suppliers[index];
    final deletedSupplier = _withSyncMeta<Supplier>(
      previousSupplier.copyWith(deletedAt: now),
      now,
      clearDeletedAt: false,
    );
    _suppliers[index] = deletedSupplier;
    _recordSyncChange(
      entityType: 'supplier',
      entityId: id,
      operation: 'delete',
      payload: deletedSupplier.toJson(),
    );
    _indexSupplierAt(index, deletedSupplier,
        previousSupplier: previousSupplier);
    final affectedPrices = _softDeleteSupplierProductPrices(
      supplierId: id,
      now: now,
      reason: 'Supplier deleted',
    );
    await _saveDirty(
      suppliers: true,
      supplierProductPrices: affectedPrices > 0,
      sync: true,
    );
    notifyListeners();
  }

  Future<void> addOrUpdateCategory(CatalogItem item) async {
    requirePermission(AppPermission.catalogManage);
    final previousItem = _categories
        .where((existing) => existing.id == item.id)
        .cast<CatalogItem?>()
        .firstOrNull;
    final syncedItem = _addOrUpdateCatalogItem(_categories, item);
    final productsChanged =
        _propagateCatalogRename('category', previousItem, syncedItem);
    _recordSyncChange(
      entityType: 'category',
      entityId: syncedItem.id,
      operation: _categories
                      .where((existing) => existing.id == syncedItem.id)
                      .length ==
                  1 &&
              syncedItem.createdAt == syncedItem.updatedAt
          ? 'create'
          : 'update',
      payload: syncedItem.toJson(),
    );
    await _saveDirty(
      categories: true,
      products: productsChanged,
      sync: true,
    );
    notifyListeners();
  }

  Future<void> addOrUpdateBrand(CatalogItem item, {String? requestId}) async {
    requirePermission(AppPermission.catalogManage);
    final sqliteDb = SqliteMigrationManager.database;
    final createIntentKey = LocalDatabaseService.isSqliteAuthoritative &&
            sqliteDb != null &&
            requestId != null
        ? _createIntentKey('brand', requestId)
        : null;
    final createIntentFingerprint = _createIntentFingerprint(item.toJson());
    if (createIntentKey != null &&
        await _isCommittedCreateIntent(
          sqliteDb!,
          createIntentKey,
          createIntentFingerprint,
        )) {
      await runtime.refreshAfterDatabaseChange(AppStore._brandsKey);
      if (!_brands.any((existing) => existing.id == item.id)) {
        throw StateError('Committed brand create intent has no brand row.');
      }
      return;
    }
    final previousItem = _brands
        .where((existing) => existing.id == item.id)
        .cast<CatalogItem?>()
        .firstOrNull;
    if (createIntentKey != null) {
      final db = sqliteDb!;
      if (previousItem != null) {
        throw StateError('A brand create intent cannot update an existing brand.');
      }
      final preparedBrands = List<CatalogItem>.from(_brands);
      final syncedItem = _addOrUpdateCatalogItem(preparedBrands, item);
      final committed = await _persistBusinessAndSync(
        db,
        entityType: 'brand',
        entityId: syncedItem.id,
        operation: 'create',
        payload: syncedItem.toJson(),
        writeBusiness: () async {
          await BusinessSqliteStore.upsertEntityPayloads(
            db,
            AppStore._brandsKey,
            <Map<String, dynamic>>[syncedItem.toJson()],
          );
          await _saveCreateIntent(
            db,
            createIntentKey,
            createIntentFingerprint,
          );
        },
        preparePayload: () async => await _isCommittedCreateIntent(
                  db,
                  createIntentKey,
                  createIntentFingerprint,
                )
            ? null
            : syncedItem.toJson(),
      );
      await runtime.refreshAfterDatabaseChange(AppStore._brandsKey);
      if (!committed && !_brands.any((existing) => existing.id == item.id)) {
        throw StateError('Committed brand create intent has no brand row.');
      }
      notifyListeners();
      return;
    }
    final syncedItem = _addOrUpdateCatalogItem(_brands, item);
    final productsChanged =
        _propagateCatalogRename('brand', previousItem, syncedItem);
    _recordSyncChange(
      entityType: 'brand',
      entityId: syncedItem.id,
      operation:
          syncedItem.createdAt == syncedItem.updatedAt ? 'create' : 'update',
      payload: syncedItem.toJson(),
    );
    await _saveDirty(
      brands: true,
      products: productsChanged,
      sync: true,
    );
    notifyListeners();
  }

  Future<void> addOrUpdateUnit(CatalogItem item) async {
    requirePermission(AppPermission.catalogManage);
    final previousItem = _units
        .where((existing) => existing.id == item.id)
        .cast<CatalogItem?>()
        .firstOrNull;
    final syncedItem = _addOrUpdateCatalogItem(_units, item);
    final productsChanged =
        _propagateCatalogRename('unit', previousItem, syncedItem);
    _recordSyncChange(
      entityType: 'unit',
      entityId: syncedItem.id,
      operation:
          syncedItem.createdAt == syncedItem.updatedAt ? 'create' : 'update',
      payload: syncedItem.toJson(),
    );
    await _saveDirty(
      units: true,
      products: productsChanged,
      sync: true,
    );
    notifyListeners();
  }

  CatalogItem _addOrUpdateCatalogItem(
    List<CatalogItem> list,
    CatalogItem item,
  ) {
    if (item.nameEn.trim().isEmpty && item.nameAr.trim().isEmpty) {
      throw ArgumentError('English or Arabic name is required.');
    }
    final normalizedEn = item.nameEn.trim().toLowerCase();
    final normalizedAr = item.nameAr.trim().toLowerCase();
    final duplicate = list.any((existing) {
      if (existing.id == item.id || existing.isDeleted) return false;
      return (normalizedEn.isNotEmpty &&
              existing.nameEn.trim().toLowerCase() == normalizedEn) ||
          (normalizedAr.isNotEmpty &&
              existing.nameAr.trim().toLowerCase() == normalizedAr);
    });
    if (duplicate) throw ArgumentError('This name already exists.');
    final index = list.indexWhere((existing) => existing.id == item.id);
    final now = DateTime.now();
    final isCreate = index == -1;
    final syncedItem = _markCatalogItemForSync(item, now, isCreate: isCreate);
    if (isCreate) {
      list.add(syncedItem);
    } else {
      list[index] = syncedItem;
    }
    return syncedItem;
  }

  bool _catalogReferenceChanged(CatalogItem? previous, CatalogItem current) {
    if (previous == null) return false;
    return _catalogReferenceValue(previous).trim().toLowerCase() !=
        _catalogReferenceValue(current).trim().toLowerCase();
  }

  bool _catalogItemMatchesValue(CatalogItem item, String value) {
    final normalized = value.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return item.code.trim().toLowerCase() == normalized ||
        item.nameEn.trim().toLowerCase() == normalized ||
        item.nameAr.trim().toLowerCase() == normalized;
  }

  int productsUsingCatalogItem(String type, CatalogItem item) {
    if (type != 'category' && type != 'unit' && type != 'brand') return 0;
    return _products.where((product) {
      if (product.isDeleted) return false;
      final value = switch (type) {
        'category' => product.category,
        'brand' => product.brand,
        _ => product.unit,
      };
      return _catalogItemMatchesValue(item, value);
    }).length;
  }

  bool _propagateCatalogRename(
    String type,
    CatalogItem? previous,
    CatalogItem current,
  ) {
    if (!_catalogReferenceChanged(previous, current)) return false;
    final oldValue = _catalogReferenceValue(previous!);
    final newValue = _catalogReferenceValue(current);
    var changed = false;
    for (var i = 0; i < _products.length; i++) {
      final product = _products[i];
      if (product.isDeleted) continue;
      final currentValue = switch (type) {
        'category' => product.category,
        'brand' => product.brand,
        _ => product.unit,
      };
      if (!_valueMatchesCatalogReference(currentValue, oldValue)) continue;
      final updatedProduct = _markProductForSync(
        switch (type) {
          'category' => product.copyWith(category: newValue),
          'brand' => product.copyWith(brand: newValue),
          _ => product.copyWith(unit: newValue),
        },
        DateTime.now(),
      );
      _products[i] = updatedProduct;
      _recordSyncChange(
        entityType: 'product',
        entityId: updatedProduct.id,
        operation: 'update',
        payload: updatedProduct.toJson(),
      );
      changed = true;
    }
    return changed;
  }

  bool _valueMatchesCatalogReference(String value, String reference) {
    final normalizedValue = value.trim().toLowerCase();
    final normalizedReference = reference.trim().toLowerCase();
    if (normalizedValue.isEmpty || normalizedReference.isEmpty) return false;
    return normalizedValue == normalizedReference;
  }

  Future<void> replaceAndDeleteCatalogItem({
    required String type,
    required CatalogItem item,
    CatalogItem? replacement,
  }) async {
    requirePermission(AppPermission.catalogManage);
    if (type != 'category' && type != 'unit') {
      throw ArgumentError('Unsupported catalog type.');
    }
    final list = type == 'category' ? _categories : _units;
    final activeItems = list.where((entry) => !entry.isDeleted).toList();
    if (activeItems.length <= 1) {
      throw StateError('At least one item must remain.');
    }
    final index = list.indexWhere((entry) => entry.id == item.id);
    if (index == -1 || list[index].isDeleted) return;

    final usageCount = productsUsingCatalogItem(type, item);
    if (usageCount > 0) {
      if (replacement == null || replacement.id == item.id) {
        throw StateError('A replacement item is required.');
      }
      if (!activeItems.any((entry) => entry.id == replacement.id)) {
        throw StateError('Replacement item was not found.');
      }
    }

    final now = DateTime.now();
    final replacementProducts = <Product>[];
    if (usageCount > 0) {
      final replacementValue = _catalogReferenceValue(replacement!);
      if (replacementValue.trim().isEmpty) {
        throw StateError('Replacement item has no usable value.');
      }
      for (var i = 0; i < _products.length; i++) {
        final product = _products[i];
        if (product.isDeleted) continue;
        final currentValue =
            type == 'category' ? product.category : product.unit;
        if (!_catalogItemMatchesValue(item, currentValue)) continue;
        final updatedProduct = _markProductForSync(
          type == 'category'
              ? product.copyWith(category: replacementValue)
              : product.copyWith(unit: replacementValue),
          now,
        );
        replacementProducts.add(updatedProduct);
      }
    }

    final deletedItem = _withSyncMeta<CatalogItem>(
      list[index].copyWith(deletedAt: now),
      now,
      clearDeletedAt: false,
    );
    if (LocalDatabaseService.isSqliteAuthoritative) {
      final db = SqliteMigrationManager.database;
      if (db == null) throw StateError('Catalog database is unavailable.');
      final catalogKey =
          type == 'category' ? AppStore._categoriesKey : AppStore._unitsKey;
      final changes = <({
        String entityType,
        String entityId,
        String operation,
        Map<String, dynamic> payload,
      })>[
        for (final product in replacementProducts)
          (
            entityType: 'product',
            entityId: product.id,
            operation: 'update',
            payload: product.toJson(),
          ),
        (
          entityType: type,
          entityId: deletedItem.id,
          operation: 'delete',
          payload: deletedItem.toJson(),
        ),
      ];
      final committed = await _persistBusinessChangesAndSync(
        db,
        changes: changes,
        writeBusiness: () async {
          if (replacementProducts.isNotEmpty) {
            await BusinessSqliteStore.upsertEntityPayloads(
              db,
              AppStore._productsKey,
              replacementProducts.map((product) => product.toJson()).toList(),
            );
          }
          await BusinessSqliteStore.upsertEntityPayloads(
            db,
            catalogKey,
            <Map<String, dynamic>>[deletedItem.toJson()],
          );
        },
      );
      if (!committed) return;
      if (replacementProducts.isNotEmpty) {
        await runtime.refreshAfterDatabaseChange(AppStore._productsKey);
      }
      await runtime.refreshAfterDatabaseChange(catalogKey);
    } else {
      for (final updatedProduct in replacementProducts) {
        final productIndex = _productIndexById[updatedProduct.id];
        if (productIndex == null) continue;
        _products[productIndex] = updatedProduct;
        _recordSyncChange(
          entityType: 'product',
          entityId: updatedProduct.id,
          operation: 'update',
          payload: updatedProduct.toJson(),
        );
      }
      list[index] = deletedItem;
      _recordSyncChange(
        entityType: type,
        entityId: deletedItem.id,
        operation: 'delete',
        payload: deletedItem.toJson(),
      );
      await _saveDirty(
        products: replacementProducts.isNotEmpty,
        categories: type == 'category',
        units: type == 'unit',
        sync: true,
      );
    }
    notifyListeners();
  }
}
