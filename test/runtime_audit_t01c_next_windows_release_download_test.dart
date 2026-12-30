import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/windows_release_catalog.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart' as m03;

class _MountedReleaseCatalog extends WindowsReleaseCatalogService {
  int fetches = 0;
  int dispatches = 0;
  final dispatchedItems = <WindowsReleaseItem>[];

  @override
  Future<List<WindowsReleaseItem>> fetchReleases() async {
    fetches++;
    return const <WindowsReleaseItem>[
        WindowsReleaseItem(
          name: 'VentioSetup-audit.exe',
          url: 'https://downloads.example.test/VentioSetup-audit.exe',
        ),
      ];
  }

  @override
  WindowsReleaseDispatch download(WindowsReleaseItem item) {
    dispatches++;
    dispatchedItems.add(item);
    return WindowsReleaseDispatch.accepted;
  }
}

void main() {
  testWidgets(
    'AUX-035 authorized Maintenance selection reaches the injected handoff once',
    (tester) async {
      m03.m03UseWideView(tester);
      final fixture = await m03.m03OpenWidgetFixture(tester);
      addTearDown(fixture.close);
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
      await tester.tap(itemButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(catalog.fetches, 1);
      expect(catalog.dispatches, 1);
      expect(catalog.dispatchedItems, hasLength(1));
      expect(catalog.dispatchedItems.single.name, 'VentioSetup-audit.exe');
      expect(catalog.dispatchedItems.single.url,
          'https://downloads.example.test/VentioSetup-audit.exe');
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

  test('AUX-035 web release handoff validates before the browser boundary', () {
    final source = File(
      'lib/core/services/windows_release_catalog_web.dart',
    ).readAsStringSync();
    final download = source.substring(source.indexOf('  WindowsReleaseDispatch download('));
    expect(download, contains("endsWith('.exe')"));
    expect(download, contains("{'http', 'https'}"));
    expect(download, contains('uri.userInfo.isNotEmpty'));
    expect(download, contains("uri.pathSegments.last.toLowerCase().endsWith('.exe')"));
    expect(download.indexOf('WindowsReleaseDispatch.rejected'),
        lessThan(download.indexOf('final handler = dispatch')));
    expect(download, contains('handler(uri, filename)'));
    expect(download, contains('html.AnchorElement'));
    expect(download, contains('WindowsReleaseDispatch.accepted'));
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
    expect(downloadHandler, isNot(contains('ventio_update_download_record_v1')));
  });
}
