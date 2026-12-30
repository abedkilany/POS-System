import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/windows_release_catalog.dart';
import 'package:ventio/core/services/windows_release_validation.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart' as m03;

class _MountedReleaseCatalog extends WindowsReleaseCatalogService {
  _MountedReleaseCatalog({
    this.releases = const <WindowsReleaseItem>[
      WindowsReleaseItem(
        name: 'VentioSetup-audit.exe',
        url: 'https://downloads.example.test/VentioSetup-audit.exe',
      ),
    ],
    this.result = WindowsReleaseDispatch.accepted,
  });

  final List<WindowsReleaseItem> releases;
  final WindowsReleaseDispatch result;
  int downloadAttempts = 0;
  int fetches = 0;
  int dispatches = 0;
  final dispatchedItems = <WindowsReleaseItem>[];

  @override
  Future<List<WindowsReleaseItem>> fetchReleases() async {
    fetches++;
    return releases;
  }

  @override
  WindowsReleaseDispatch download(WindowsReleaseItem item) {
    downloadAttempts++;
    dispatches++;
    dispatchedItems.add(item);
    return result;
  }
}

void main() {
  testWidgets(
    'AUX-035 authorized Maintenance selection reaches the injected handoff once',
    (tester) async {
      m03.m03UseWideView(tester);
      final tempDirectory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('aux035-release-'),
      ))!;
      addTearDown(() => tempDirectory.delete(recursive: true));
      final databaseFile = File(
        '${tempDirectory.path}${Platform.pathSeparator}handoff.sqlite',
      );
      final secureStorage = <String, String>{};
      final fixture = (await tester.runAsync(
        () => m03.M03Fixture.open(
          file: databaseFile,
          secureStorageValues: secureStorage,
        ),
      ))!;
      final catalog = _MountedReleaseCatalog();
      await tester.pumpWidget(
        m03.m03App(
          MaintenancePage(store: fixture.store, releaseCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final picker = find.widgetWithText(
        OutlinedButton,
        tr.text('windows_installer_versions'),
      );
      expect(tester.widget<OutlinedButton>(picker).onPressed, isNotNull);
      await tester.tap(picker);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final itemButton = find.widgetWithText(
        FilledButton,
        tr.text('download'),
      );
      await tester.runAsync(() => tester.tap(itemButton));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(catalog.fetches, 1);
      expect(catalog.dispatches, 1);
      expect(catalog.dispatchedItems, hasLength(1));
      expect(catalog.dispatchedItems.single.name, 'VentioSetup-audit.exe');
      expect(catalog.dispatchedItems.single.url,
          'https://downloads.example.test/VentioSetup-audit.exe');
      final serialized = (await tester.runAsync(() async {
        final row = await fixture.database.customSelect(
          "SELECT value FROM local_key_values WHERE key = "
          "'windows_release_handoff_receipt_v1'",
        ).getSingle();
        return row.read<String>('value');
      }))!;
      final receipt = jsonDecode(serialized) as Map;
      expect(receipt['schemaVersion'], 1);
      expect(receipt['name'], 'VentioSetup-audit.exe');
      expect(receipt['url'], 'https://downloads.example.test/VentioSetup-audit.exe');
      expect(receipt['dispatchResult'], 'accepted');
      expect(receipt['externalTransferCompletionObserved'], false);

      final recordedAt = DateTime.parse(receipt['recordedAtUtc'] as String);
      expect(recordedAt.isUtc, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(fixture.close);
      final reopened = (await tester.runAsync(
        () => m03.M03Fixture.open(
          file: databaseFile,
          preserveExistingIdentity: true,
          secureStorageValues: secureStorage,
        ),
      ))!;
      final reopenedSerialized = await tester.runAsync(() async {
        final row = await reopened.database.customSelect(
          "SELECT value FROM local_key_values WHERE key = "
          "'windows_release_handoff_receipt_v1'",
        ).getSingle();
        return row.read<String>('value');
      });
      expect(reopenedSerialized, serialized);
      expect(
        LocalDatabaseService.getString('windows_release_handoff_receipt_v1'),
        serialized,
      );
      expect(catalog.dispatches, 1);
    },
  );

  testWidgets(
    'AUX-035 denied maintenance role cannot open the release picker',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      final catalog = _MountedReleaseCatalog();
      await fixture.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 't01c-a06-aux035-denied',
          fullName: 'AUX-035 denied actor',
          username: 'aux035-denied',
          passwordHash: '',
          roleId: 'aux035-denied',
        ),
        currentRole: 'AUX-035 denied actor',
        permissions: const <String>{},
        rememberLogin: false,
      );
      await tester.pumpWidget(
        m03.m03App(
          MaintenancePage(store: fixture.store, releaseCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      final picker = find.widgetWithText(
        OutlinedButton,
        tr.text('windows_installer_versions'),
      );

      expect(tester.widget<OutlinedButton>(picker).onPressed, isNull);
      expect(catalog.fetches, 0);
      expect(catalog.dispatches, 0);
    },
  );

  testWidgets(
    'AUX-035 rechecks maintenance permission before download dispatch',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final catalog = _MountedReleaseCatalog();
      final actor = const AppUser(
        id: 't01c-a06-aux035-revoked',
        fullName: 'AUX-035 changing actor',
        username: 'aux035-changing',
        passwordHash: '',
        roleId: 'aux035-changing',
      );
      await fixture.store.security.applySessionUser(
        activeUser: actor,
        currentRole: 'AUX-035 changing actor',
        permissions: Set<String>.from(AppPermission.all),
        rememberLogin: false,
      );
      await tester.pumpWidget(
        m03.m03App(
          MaintenancePage(store: fixture.store, releaseCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('windows_installer_versions'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(catalog.fetches, 1);

      await fixture.store.security.applySessionUser(
        activeUser: actor,
        currentRole: 'AUX-035 changing actor',
        permissions: const <String>{},
        rememberLogin: false,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('download')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(catalog.dispatches, 0);
      expect(find.text(tr.text('access_denied')), findsOneWidget);
    },
  );

  testWidgets(
    'AUX-035 malformed release metadata stops before the mounted handoff',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
      final catalog = _MountedReleaseCatalog(
        releases: const <WindowsReleaseItem>[
          WindowsReleaseItem(
            name: '../bad-installer.exe',
            url: 'file:///bad-installer.exe',
          ),
        ],
        result: WindowsReleaseDispatch.rejected,
      );
      await tester.pumpWidget(
        m03.m03App(
          MaintenancePage(store: fixture.store, releaseCatalog: catalog),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      await tester.tap(find.widgetWithText(
        OutlinedButton,
        tr.text('windows_installer_versions'),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('../bad-installer.exe'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('download')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(catalog.fetches, 1);
      expect(catalog.downloadAttempts, 1);
      expect(catalog.dispatches, 0);
      expect(catalog.dispatchedItems, isEmpty);
      expect(find.text('Download could not be started.'), findsOneWidget);
      expect(
        await fixture.database.customSelect(
          "SELECT key FROM local_key_values WHERE key = "
          "'windows_release_handoff_receipt_v1'",
        ).get(),
        isEmpty,
        reason: 'rejected external handoff creates no updater success record',
      );
    },
  );

  test('AUX-035 web release handoff validates before the browser boundary', () {
    final source = File('lib/core/services/windows_release_validation.dart')
        .readAsStringSync();
    final web = File('lib/core/services/windows_release_catalog_web.dart')
        .readAsStringSync();
    final download = source;
    expect(download, contains("endsWith('.exe')"));
    expect(download, contains("{'http', 'https'}"));
    expect(download, contains('uri.userInfo.isNotEmpty'));
    expect(download, contains("uri.pathSegments.last.toLowerCase().endsWith('.exe')"));
    expect(download, contains("filename.contains('/')"));
    expect(download, contains("filename.contains('\\\\')"));
    expect(download, contains("uri.host.isEmpty"));
    expect(
      web,
      contains('validatedWindowsReleaseUri(name: filename, url: item.url)'),
    );
    expect(
      web,
      contains('if (uri == null) return WindowsReleaseDispatch.rejected'),
    );
    expect(
      web.indexOf('if (uri == null)'),
      lessThan(web.indexOf('final handler = dispatch')),
    );
    expect(web, contains('handler(uri, filename)'));
    expect(web, contains('html.AnchorElement'));
    expect(web, contains('WindowsReleaseDispatch.accepted'));
  });

  test('AUX-035 LoginGate injects the same catalog for selection and dispatch', () {
    final page = File(
      'lib/features/security/login_gate_page.dart',
    ).readAsStringSync();
    final handler = File(
      'lib/features/security/login_gate_page_methods_02.dart',
    )
        .readAsStringSync();
    expect(page, contains('final WindowsReleaseCatalogService? releaseCatalog'));
    expect(handler, contains('widget.releaseCatalog ?? WindowsReleaseCatalogService()'));
    expect(handler, contains('releaseCatalog.fetchReleases()'));
    expect(handler, contains('releaseCatalog.download(item)'));
    expect(handler, contains('validatedWindowsReleaseUri('));
    expect(
      handler.indexOf('validatedWindowsReleaseUri('),
      lessThan(handler.indexOf('releaseCatalog.download(item)')),
    );
    expect(handler, contains('AppPermission.maintenanceManage'));
    expect(handler, contains('_canDispatchWindowsRelease()'));
  });

  test('AUX-035 Maintenance allows and rechecks the authorized dispatch route', () {
    final page = File(
      'lib/features/maintenance/maintenance_page_split_01.dart',
    ).readAsStringSync();
    final handler = File(
      'lib/features/maintenance/maintenance_page_split_02.dart',
    ).readAsStringSync();
    expect(page, contains('final WindowsReleaseCatalogService? releaseCatalog'));
    expect(handler, contains('widget.store.security.canManageMaintenance'));
    expect(handler, contains('validatedWindowsReleaseUri('));
    expect(
      handler.indexOf('validatedWindowsReleaseUri('),
      lessThan(handler.indexOf('releaseCatalog.download(item)')),
    );
    expect(handler, contains('releaseCatalog.download(item)'));
  });

  test('AUX-035 native service never reports a browser download as complete', () {
    final source = File(
      'lib/core/services/windows_release_catalog_stub.dart',
    ).readAsStringSync();
    expect(source, contains('WindowsReleaseDispatch download'));
    expect(source, contains('WindowsReleaseDispatch.rejected'));
  });

  test('AUX-035 physical download and restart remain external-provider boundaries', () {
    final web = File(
      'lib/core/services/windows_release_catalog_web.dart',
    ).readAsStringSync();
    final receipt = File(
      'lib/core/services/windows_release_handoff_receipt_service.dart',
    ).readAsStringSync();
    final maintenance = File(
      'lib/features/maintenance/maintenance_page_split_02.dart',
    ).readAsStringSync();
    final downloadStart = maintenance.indexOf('Future<void> _showWindowsInstallerReleases()');
    final downloadEnd = maintenance.indexOf('\n  Future<void> ', downloadStart + 1);
    final downloadHandler = maintenance.substring(downloadStart, downloadEnd);

    expect(web, contains('Returns accepted when the browser handoff was initiated'));
    expect(web, contains('cannot observe completion or failure of the external byte transfer'));
    expect(downloadHandler, contains('releaseCatalog.fetchReleases()'));
    expect(downloadHandler, contains('releaseCatalog.download(item)'));
    expect(downloadHandler, isNot(contains('LocalDatabaseService.')));
    expect(downloadHandler, contains('WindowsReleaseHandoffReceiptService'));
    expect(receipt, contains("'dispatchResult': 'accepted'"));
    expect(receipt, contains("'externalTransferCompletionObserved': false"));
    expect(receipt, contains('LocalDatabaseService.setString('));
    expect(receipt, contains("'windows_release_handoff_receipt_v1'"));
  });

  test('AUX-034 reversal stays outside the updater launch and trusted artifact boundary', () {
    final shell = File('lib/app_split_02.dart').readAsStringSync();
    final appUpdate = File('lib/core/services/app_update_service_io.dart')
        .readAsStringSync();
    final launchStart = appUpdate.indexOf('Future<void> launchInstaller(');
    final launchEnd = appUpdate.indexOf('Future<String> downloadAndInstall(', launchStart);
    final launchMethod = appUpdate.substring(launchStart, launchEnd);

    expect(shell, contains('await _updateService.launchInstaller(installerPath)'));
    expect(shell, isNot(contains('restoreFromBackup')));
    expect(shell, isNot(contains('rollbackToPreviousVersion')));
    expect(launchMethod, contains('await getDownloadedInstallerPath(update)'));
    expect(launchMethod, contains('verifiedPath != installerPath'));
    expect(launchMethod, contains('await Process.start('));
    expect(launchMethod, isNot(contains('restoreFromBackup')));
    expect(launchMethod, isNot(contains('previousInstaller')));
    expect(_aux034ExternalRecoveryBoundary['status'], 'EXTERNAL_ONLY_NOT_RUN');
    expect(_aux034ExternalRecoveryBoundary['requiredRecovery'],
        'trusted previous installer and verified compatible pre-update backup');
  });
}
