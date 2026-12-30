import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

void main() {
  test('AUD-T01C-NEXT-A03-AUX-080 migration records progress before cleanup',
      () {
    final source = _library('lib/core/services/account_auth_service.dart');
    final start = source.indexOf('static Future<void> migrateLegacySecrets()');
    final end = source.indexOf('\n  static Future<void> clear()', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final migration = source.substring(start, end);

    final progress = migration.indexOf("'secure_write_pending'");
    final write = migration.indexOf('LocalDatabaseService.setSecureString(');
    final readback = migration.indexOf('Secure authentication token verification failed.');
    final cleanup = migration.indexOf("jsonEncode(json)");
    final complete = migration.indexOf("'complete'");
    expect(progress, greaterThanOrEqualTo(0));
    expect(write, greaterThan(progress));
    expect(readback, greaterThan(write));
    expect(cleanup, greaterThan(readback));
    expect(complete, greaterThan(cleanup));
    expect(migration, contains("..remove('adminToken')"));
    expect(migration, contains("..remove('accountToken')"));
    expect(migration, contains("..remove('refreshToken')"));
    expect(migration, contains('Keep authentication unavailable rather than exposing or guessing tokens.'));
  });
}
