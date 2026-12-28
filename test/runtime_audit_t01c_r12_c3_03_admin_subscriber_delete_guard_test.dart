import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('admin page suppresses a duplicate same-subscriber delete in flight',
      () {
    final source = _library(
      'lib/features/admin/admin_subscribers_page_split_01.dart',
    );
    final delete = _method(
      source,
      'Future<void> _deleteSubscriber(AdminSubscriber subscriber)',
    );

    expect(source, contains('final Set<String> _deletingSubscriberIds'));
    expect(delete, contains('_deletingSubscriberIds.add(subscriber.accountId)'));
    expect(
      delete,
      contains('if (!_deletingSubscriberIds.add(subscriber.accountId)) return'),
    );
    expect(delete, contains('await showDialog<bool>('));
    expect(delete, contains('await _service.deleteAdminSubscriber('));
    expect(delete, contains('} finally {'));
    expect(
      delete,
      contains('_deletingSubscriberIds.remove(subscriber.accountId)'),
    );
    expect(
      delete.indexOf('if (!_deletingSubscriberIds.add(subscriber.accountId))'),
      lessThan(delete.indexOf('try {')),
    );
    expect(
      delete.indexOf('try {'),
      lessThan(delete.indexOf('final tr = AppLocalizations.of(context);')),
    );
  });
}
