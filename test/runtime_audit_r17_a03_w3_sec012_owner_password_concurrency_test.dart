import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'AUD-T01C-R17-A03-W3-SEC-012-C-01 owner password dialog suppresses overlapping submit dispatch',
    () {
      final source = _library(
        'lib/features/account/store_account_dashboard_page.dart',
      );
      final changePassword = _method(source, 'Future<void> _changePassword()');
      final submit = changePassword.substring(
        changePassword.indexOf('Future<void> submit() async {'),
        changePassword.indexOf('\n            return AlertDialog('),
      );
      final duplicateGuard = submit.indexOf('if (saving) return;');
      final remoteDispatch =
          submit.indexOf('await AccountAuthService().changePassword(');

      expect(duplicateGuard, greaterThanOrEqualTo(0));
      expect(remoteDispatch, greaterThan(duplicateGuard));
      expect(submit, contains('setDialogState(() => saving = true)'));
      expect(submit, contains('setDialogState(() => saving = false)'));
      expect(
        submit,
        contains('await widget.store.security.applyStoreOwnerCredentials('),
      );
    },
  );
}
