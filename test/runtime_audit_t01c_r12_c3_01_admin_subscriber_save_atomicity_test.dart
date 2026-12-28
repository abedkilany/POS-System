import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test('admin subscriber save serializes retries and keeps rejected edits open',
      () {
    final source = _library(
      'lib/features/admin/admin_subscribers_page_split_01.dart',
    );
    final edit = _method(
      source,
      'Future<void> _editSubscriber(AdminSubscriber subscriber)',
    );

    expect(edit, contains('var isSaving = false;'));
    expect(edit, contains('onPressed: isSaving'));
    expect(edit, contains('isSaving = true;'));
    expect(edit, contains('await _service.updateAdminSubscriber('));
    expect(edit, contains('if (!result.ok)'));
    expect(edit, contains('setDialogState(() => localError = result.message)'));
    expect(edit, contains('Navigator.of(dialogContext).pop(true)'));
    expect(edit, contains('} finally {'));
    expect(edit, contains('setDialogState(() => isSaving = false)'));
    expect(edit, contains('catch (error)'));
  });
}
