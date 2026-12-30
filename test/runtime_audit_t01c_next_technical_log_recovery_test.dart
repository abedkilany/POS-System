import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _source(String path) => readDartLibrarySource(path);

String _method(String source, String prefix) =>
    extractDartMethodSource(source, prefix);

void main() {
  test(
    'AUD-T01C-R18-A05-TECHNICAL-LOG-RECOVERY-01 cleanup retention and confirmed clear leave audit history separate',
    () {
      final logger = _source('lib/core/services/app_logging_service_split_01.dart');
      final cleanup = _method(logger, 'static Future<int> cleanup(');
      final deleteAll = _method(logger, 'static Future<int> deleteAll(');
      final diagnostics = _source('lib/features/maintenance/diagnostics_page.dart');
      final cleanupAction = _method(diagnostics, 'Future<void> _cleanupOldLogs()');
      final clearAction = _method(diagnostics, 'Future<void> _clearTechnicalLogs(');

      expect(cleanup, contains('Duration(days: 14)'));
      expect(cleanup, contains('DELETE FROM app_logs WHERE is_important = 0 AND created_at < ?'));
      expect(cleanup, isNot(contains('DELETE FROM audit_logs')));
      expect(deleteAll, contains('DELETE FROM app_logs'));
      expect(deleteAll, isNot(contains('DELETE FROM audit_logs')));
      expect(cleanupAction, contains('AppPermission.maintenanceManage'));
      expect(cleanupAction, contains('AppLogger.cleanup()'));
      expect(clearAction, contains('AppPermission.maintenanceManage'));
      expect(clearAction, contains('showDialog<bool>'));
      expect(clearAction, contains('if (!confirmed || !mounted) return'));
      expect(clearAction, contains('AppLogger.deleteAll(includeImportant: includeImportant)'));
      expect(clearAction, isNot(contains('restore')));
      expect(clearAction, isNot(contains('undo')));
    },
  );
}
