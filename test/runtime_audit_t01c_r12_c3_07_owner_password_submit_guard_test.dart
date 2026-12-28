import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('owner password dialog guards and releases its pending submit', () {
    final source = _library(
      'lib/features/account/store_account_dashboard_page.dart',
    );
    final changePassword = _method(source, 'Future<void> _changePassword()');
    final submit = changePassword.substring(
      changePassword.indexOf('Future<void> submit() async {'),
      changePassword.indexOf('\n            return PopScope('),
    );

    expect(changePassword, contains('barrierDismissible: false'));
    expect(changePassword, contains('return PopScope(\n              canPop: !saving'));
    expect(changePassword, contains('canPop: !saving'));
    expect(changePassword, contains('absorbing: saving'));
    expect(submit, contains('if (saving) return;'));
    expect(submit, contains('setDialogState(() => saving = true)'));
    expect(submit, contains('await AccountAuthService().changePassword('));
    expect(submit, contains('catch (error)'));
    expect(submit, contains('} finally {'));
    expect(submit, contains('setDialogState(() => saving = false)'));
  });
}
