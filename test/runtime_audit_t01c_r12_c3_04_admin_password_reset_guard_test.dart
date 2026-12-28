import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('admin page serializes password reset requests per subscriber', () {
    final source = _library(
      'lib/features/admin/admin_subscribers_page_split_01.dart',
    );
    final reset = _method(
      source,
      'Future<void> _issuePasswordReset(AdminSubscriber subscriber)',
    );

    expect(source, contains('final Set<String> _issuingPasswordResetIds'));
    expect(
      reset,
      contains('if (!_issuingPasswordResetIds.add(subscriber.accountId)) return'),
    );
    expect(reset, contains('await _service.createAdminPasswordReset('));
    expect(reset, contains('if (!result.ok)'));
    expect(reset, contains('result.resetCode'));
    expect(reset, contains('} finally {'));
    expect(reset, contains('reasonController?.dispose()'));
    expect(reset, contains('_issuingPasswordResetIds.remove(subscriber.accountId)'));
    expect(
      reset.indexOf('if (!_issuingPasswordResetIds.add(subscriber.accountId))'),
      lessThan(reset.indexOf('try {')),
    );
    expect(
      reset.indexOf('try {'),
      lessThan(reset.indexOf('final tr = AppLocalizations.of(context);')),
    );
  });
}
