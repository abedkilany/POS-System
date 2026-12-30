import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AUX-035 web release handoff validates before the browser boundary', () {
    final source = File(
      'lib/core/services/windows_release_catalog_web.dart',
    ).readAsStringSync();
    final download = source.substring(source.indexOf('  WindowsReleaseDispatch download('));
    expect(download, contains("endsWith('.exe')"));
    expect(download, contains("{'http', 'https'}"));
    expect(download, contains('uri.userInfo.isNotEmpty'));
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
  });

  test('AUX-035 native service never reports a browser download as complete', () {
    final source = File(
      'lib/core/services/windows_release_catalog_stub.dart',
    ).readAsStringSync();
    expect(source, contains('WindowsReleaseDispatch download'));
    expect(source, contains('WindowsReleaseDispatch.rejected'));
  });
}
