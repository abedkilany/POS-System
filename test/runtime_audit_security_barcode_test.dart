import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<bool> _authorize(AppStore store, String action) {
  return store.security.authorizeSensitiveAction(
    action: action,
    password: 'OwnerPass123',
  );
}

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('Security identity behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
    });

    test(
      'user edits normalize names and permission overrides and reject invalid accounts',
      () async {
        final user = AppUser(
          id: 'security-user-1',
          fullName: '  Sales Clerk  ',
          username: '  SALES_CLERK ',
          passwordHash: '',
          roleId: 'admin',
          extraPermissions: const {
            AppPermission.salesView,
            'unknown.permission',
          },
          deniedPermissions: const {AppPermission.salesCancel},
        );

        expect(await _authorize(store, SensitiveAction.usersManage), isTrue);
        await store.security.addOrUpdateUser(user, password: 'StaffPass123');

        final created =
            store.security.users.singleWhere((item) => item.id == user.id);
        expect(created.fullName, 'Sales Clerk');
        expect(created.username, 'sales_clerk');
        expect(created.passwordHash, isNot('StaffPass123'));
        expect(created.extraPermissions, {AppPermission.salesView});
        expect(created.deniedPermissions, {AppPermission.salesCancel});

        expect(await _authorize(store, SensitiveAction.usersManage), isTrue);
        await store.security.addOrUpdateUser(
          created.copyWith(
            fullName: '  Senior Clerk ',
            username: '  senior_clerk ',
            isActive: false,
            extraPermissions: const {AppPermission.salesPrint},
          ),
        );
        final edited =
            store.security.users.singleWhere((item) => item.id == user.id);
        expect(edited.fullName, 'Senior Clerk');
        expect(edited.username, 'senior_clerk');
        expect(edited.isActive, isFalse);
        expect(edited.extraPermissions, {AppPermission.salesPrint});
        final persistedUser = (await BusinessSqliteStore.readUsers(
          SqliteMigrationManager.database!,
        )).singleWhere((item) => item.id == user.id);
        expect(persistedUser.fullName, 'Senior Clerk');
        expect(persistedUser.username, 'senior_clerk');
        expect(persistedUser.isActive, isFalse);
        expect(persistedUser.extraPermissions, {AppPermission.salesPrint});

        expect(await _authorize(store, SensitiveAction.usersManage), isTrue);
        await expectLater(
          store.security.addOrUpdateUser(
            AppUser(
              id: 'security-user-duplicate',
              fullName: 'Duplicate User',
              username: ' SENIOR_CLERK ',
              passwordHash: '',
              roleId: 'admin',
            ),
            password: 'AnotherPass123',
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.security.addOrUpdateUser(
            const AppUser(
              id: 'security-user-invalid-role',
              fullName: 'Invalid Role',
              username: 'invalid_role',
              passwordHash: '',
              roleId: 'missing-role',
            ),
            password: 'AnotherPass123',
          ),
          throwsArgumentError,
        );
      },
    );

    test(
      'role edits filter unknown permissions and protect system or assigned roles',
      () async {
        final role = UserRole(
          id: 'security-role-1',
          name: '  Cashier ',
          permissions: const {
            AppPermission.salesView,
            'unknown.permission',
          },
        );
        expect(await _authorize(store, SensitiveAction.rolesManage), isTrue);
        await store.security.addOrUpdateRole(role);
        expect(
          store.security.roleById(role.id)!.permissions,
          {AppPermission.salesView},
        );

        expect(await _authorize(store, SensitiveAction.rolesManage), isTrue);
        await store.security.addOrUpdateRole(
          role.copyWith(
            name: '  Senior Cashier ',
            permissions: const {
              AppPermission.salesView,
              AppPermission.salesCreate,
              'unknown.permission',
            },
          ),
        );
        final edited = store.security.roleById(role.id)!;
        expect(edited.name, 'Senior Cashier');
        expect(
          edited.permissions,
          {AppPermission.salesView, AppPermission.salesCreate},
        );
        final persistedRole = (await BusinessSqliteStore.readRoles(
          SqliteMigrationManager.database!,
        )).singleWhere((item) => item.id == role.id);
        expect(persistedRole.name, 'Senior Cashier');
        expect(
          persistedRole.permissions,
          {AppPermission.salesView, AppPermission.salesCreate},
        );

        expect(await _authorize(store, SensitiveAction.rolesManage), isTrue);
        await expectLater(
          store.security.addOrUpdateRole(
            store.security.roleById('admin')!.copyWith(name: 'Changed Admin'),
          ),
          throwsStateError,
        );
        await expectLater(
          store.security.deleteRole('admin'),
          throwsStateError,
        );

        expect(await _authorize(store, SensitiveAction.usersManage), isTrue);
        await store.security.addOrUpdateUser(
          const AppUser(
            id: 'role-assigned-user',
            fullName: 'Role Assigned User',
            username: 'role_assigned_user',
            passwordHash: '',
            roleId: 'security-role-1',
          ),
          password: 'RoleUserPass123',
        );
        expect(await _authorize(store, SensitiveAction.rolesManage), isTrue);
        await expectLater(
          store.security.deleteRole(role.id),
          throwsStateError,
        );
      },
    );

    test(
      'support password reset rejects missing or inactive accounts and short passwords',
      () async {
        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: 'missing_user',
            newPassword: 'NewSupportPass123',
          ),
          isFalse,
        );
        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: 'owner',
            newPassword: '12345',
          ),
          isFalse,
        );

        expect(await _authorize(store, SensitiveAction.usersManage), isTrue);
        await store.security.addOrUpdateUser(
          const AppUser(
            id: 'inactive-support-reset-user',
            fullName: 'Inactive Support User',
            username: 'inactive_support_user',
            passwordHash: '',
            roleId: 'admin',
            isActive: false,
          ),
          password: 'InactivePass123',
        );
        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: 'inactive_support_user',
            newPassword: 'NewSupportPass123',
          ),
          isFalse,
        );

        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: '  OWNER ',
            newPassword: '  SupportPass123 ',
          ),
          isTrue,
        );
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(await store.security.login(' OWNER ', 'SupportPass123'), isTrue);
      },
    );

    test(
      'owner identity recovery validates identifiers and can provision without starting a session',
      () async {
        await expectLater(
          store.security.recoverOnlineStoreOwnerIdentity(
            storeId: 'invalid-store',
            branchId: 'BR-RECOVERY1',
            storeName: 'Recovered Store',
            username: 'owner',
            password: 'RecoveryPass123',
            activateUser: false,
          ),
          throwsArgumentError,
        );
        expect(store.runtime.identity.storeId, 'ST-PHASE5');

        await store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'ST-RECOVERY1',
          branchId: 'BR-RECOVERY1',
          storeName: 'Recovered Store',
          username: ' OWNER ',
          password: 'RecoveryPass123',
          deviceRole: DeviceRole.host,
          syncMode: SyncMode.localOnly,
          activateUser: false,
        );

        expect(store.runtime.identity.storeId, 'ST-RECOVERY1');
        expect(store.runtime.identity.branchId, 'BR-RECOVERY1');
        expect(store.runtime.identity.deviceRole, DeviceRole.host);
        expect(store.runtime.identity.syncMode, SyncMode.localOnly);
        expect(store.runtime.identity.activeSyncTransport, isEmpty);
        expect(store.runtime.profile.name, 'Recovered Store');
        expect(store.security.activeUser, isNull);
        expect(
          store.security.users.where((item) => item.username == 'owner'),
          hasLength(1),
        );
        expect(await store.security.login('owner', 'RecoveryPass123'), isTrue);
      },
    );

    test(
      'owner credential updates normalize the account and replace its local password',
      () async {
        expect(
          await _authorize(store, SensitiveAction.storeOwnerCredentials),
          isTrue,
        );
        await expectLater(
          store.security.applyStoreOwnerCredentials(
            username: 'new_owner',
            password: '12345',
          ),
          throwsArgumentError,
        );

        expect(
          await _authorize(store, SensitiveAction.storeOwnerCredentials),
          isTrue,
        );
        await store.security.applyStoreOwnerCredentials(
          username: '  NewOwner ',
          fullName: '  New Store Owner ',
          password: '  OwnerChanged123 ',
        );

        final owner = store.security.storeOwnerUser!;
        expect(owner.username, 'newowner');
        expect(owner.fullName, 'New Store Owner');
        expect(owner.roleId, 'admin');
        expect(owner.extraPermissions, isEmpty);
        expect(owner.deniedPermissions, isEmpty);
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(
          await store.security.login(' NEWOWNER ', 'OwnerChanged123'),
          isTrue,
        );
      },
    );
  });

  group('Security page source contracts', () {
    test(
      'support password reset validates the draft before remote confirmation and local update',
      () {
        final source =
            _source('lib/features/security/login_gate_page_methods_02.dart');
        expect(source, contains('AccountAuthService().confirmSupportPasswordReset('));
        expect(source, contains("if (!result.ok) {"));
        expect(source, contains('applySupportPasswordResetToLocalUser('));
        expect(source, contains("draft.loginName.split('@').first"));
        expect(source, contains('password != confirmController.text'));
      },
    );

    test(
      'online registration provisions the owner after server success without activating a session',
      () {
        final source =
            _source('lib/features/security/login_gate_page_methods_02.dart');
        expect(source, contains("storeName == 'ventio'"));
        expect(source, contains('AccountAuthService().register('));
        expect(source, contains('cacheOnlineResult(onlineResult,'));
        expect(source, contains('recoverOnlineStoreOwnerIdentity('));
        expect(source, contains('activateUser: false'));
        expect(source, contains('await widget.store.security.logout();'));
      },
    );

    test(
      'store identity recovery requires an online session and applies the server identity',
      () {
        final source =
            _source('lib/features/security/login_gate_page_methods_01.dart');
        expect(source, contains('cache.accountToken.trim().isEmpty'));
        expect(source, contains('widget.store.security.hasLocalAdminUser'));
        expect(source, contains('DirectControlPlaneService('));
        expect(source, contains('recoverExistingStoreIdentityFromDirect('));
        expect(source, contains('recoverOnlineStoreOwnerIdentity('));
        expect(source, contains('previousIdentity.syncMode'));
      },
    );

    test(
      'online owner password change re-authenticates and syncs only the matching local owner',
      () {
        final source =
            _source('lib/features/account/store_account_dashboard_page.dart');
        expect(source, contains('authorizeSensitiveAction('));
        expect(source, contains('SensitiveAction.storeOwnerCredentials'));
        expect(source, contains('AccountAuthService().changePassword('));
        expect(source, contains('cache.storeId.trim()'));
        expect(source, contains('applyStoreOwnerCredentials('));
      },
    );

    test(
      'suspended client resume action syncs and confirms the host suspension has cleared',
      () {
        final source =
            _source('lib/features/security/login_gate_page_methods_01.dart');
        expect(source, contains('if (!widget.store.runtime.identity.isClient) return;'));
        expect(source, contains('activeEngine(widget.store).syncNow()'));
        expect(
          source,
          contains('result.ok && !widget.store.runtime.isSuspendedByHost'),
        );
        expect(source, contains('client_resume_detected'));
        expect(source, contains('client_still_suspended'));
      },
    );
  });

  group('Barcode page source contracts', () {
    test(
      'scanner returns one trimmed nonempty barcode and emits feedback',
      () {
        final source = _source('lib/features/barcode/barcode_scanner_page.dart');
        expect(source, contains('if (_handled) return;'));
        expect(source, contains('barcode.rawValue?.trim()'));
        expect(source, contains('if (code == null || code.isEmpty) continue;'));
        expect(source, contains('BarcodeFeedbackService.play()'));
        expect(source, contains('Navigator.of(context).pop(code);'));
      },
    );

    test(
      'barcode labels deduplicate targets, bound quantities, and pass selected data to PDF printing',
      () {
        final source = _source('lib/features/barcode/barcode_labels_page.dart');
        expect(source, contains('!seen.add(barcode.toLowerCase())'));
        expect(source, contains('quantity.clamp(0, 999)'));
        expect(source, contains('final selected = _products'));
        expect(source, contains('if (selected.isEmpty) return;'));
        expect(source, contains('await _saveLastPrintOptions(options)'));
        expect(source, contains('BarcodeLabelPdfService.printLabels('));
        expect(source, contains('priceCurrency: target.unit.originalCurrency'));
      },
    );

    test(
      'missing barcode generation requires permission and confirmation before saving',
      () {
        final source = _source('lib/features/barcode/barcode_labels_page.dart');
        expect(source, contains('if (!widget.store.security.canManageProducts || _generating) return;'));
        expect(source, contains('final confirmed = await _confirmGeneration('));
        expect(source, contains('if (!confirmed || !mounted) return;'));
        expect(source, contains('product.barcode.trim().isEmpty'));
        expect(source, contains('product.copyWith(barcode: _newBarcode())'));
      },
    );

    test(
      'product, sale-unit, and quick-purchase barcode generation avoids used values and computes a check digit',
      () {
        final productSource =
            _source('lib/features/products/products_page_methods_03.dart');
        final unitSource =
            _source('lib/features/products/products_page_components_04.dart');
        final quickPurchaseSource =
            _source('lib/features/purchases/purchases_page_dialog_actions_01.dart');
        expect(productSource, contains('void _generateBarcode()'));
        expect(productSource, contains('final checkDigit = (10 - (sum % 10)) % 10;'));
        expect(productSource, contains('} while (used.contains(value));'));
        expect(unitSource, contains('void _generateUnitBarcode(_SaleUnitDraft unit)'));
        expect(unitSource, contains('...existingBarcodes.map((value) => value.trim())'));
        expect(unitSource, contains('...saleUnits.map((item) => item.barcode.trim())'));
        expect(unitSource, contains("value = '\$body\${(10 - (sum % 10)) % 10}';"));
        expect(quickPurchaseSource, contains('String generateBarcode() {'));
        expect(quickPurchaseSource, contains('final used = widget.store.catalog.products'));
        expect(quickPurchaseSource, contains('barcodeQuickController.text = generateBarcode()'));
        expect(quickPurchaseSource, contains('barcode: barcodeQuickController.text.trim()'));
      },
    );

    test(
      'copy barcode ignores blank input and writes the trimmed value to clipboard',
      () {
        final source =
            _source('lib/features/products/products_page_methods_03.dart');
        expect(source, contains('Future<void> _copyBarcode() async'));
        expect(source, contains('final code = barcodeController.text.trim();'));
        expect(source, contains('if (code.isEmpty) return;'));
        expect(source, contains('Clipboard.setData(ClipboardData(text: code));'));
        expect(source, contains("text('barcode_copied')"));
      },
    );
  });
}
