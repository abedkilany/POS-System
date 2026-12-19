import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'diagnostics refresh applies filters and clears loading after both log queries',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final refresh = _method(source, 'Future<void> _refresh()');

      expect(refresh, contains('setState(() => _loading = true)'));
      expect(refresh, contains('level: _selectedLevel'));
      expect(refresh, contains('area: _selectedArea.isEmpty ? null : _selectedArea'));
      expect(refresh, contains('entityType: _selectedEntityType.isEmpty ? null : _selectedEntityType'));
      expect(refresh, contains('limit: 1000'));
      expect(refresh, contains('search: search'));
      expect(refresh, contains('if (!mounted) return'));
      expect(refresh, contains('_appLogs = appLogs'));
      expect(refresh, contains('_auditLogs = auditLogs'));
      expect(refresh, contains('_loading = false'));
    },
  );

  test(
    'copying diagnostics report builds content and reports clipboard completion',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final copy = _method(source, 'Future<void> _copyReport()');

      expect(copy, contains('final report = await _buildReport()'));
      expect(copy, contains('Clipboard.setData(ClipboardData(text: report))'));
      expect(copy, contains("tr.text('diagnostic_report_copied')"));
      expect(copy, contains('if (!mounted) return'));
    },
  );

  test(
    'displayed diagnostics export uses active filters and only the loaded rows',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final download = _method(source, 'Future<void> _downloadDisplayedData()');
      final buildData = _method(source, 'Future<String> _buildPageData()');

      expect(download, contains('final data = await _buildPageData()'));
      expect(download, contains('ventio_diagnostics_displayed_'));
      expect(download, contains("tr.text('save_cancelled')"));
      expect(download, contains("tr.text('displayed_diagnostics_downloaded')"));
      expect(buildData, contains("'filters': <String, dynamic>{"));
      expect(buildData, contains("'search': _searchController.text.trim()"));
      expect(buildData, contains("'area': _selectedArea"));
      expect(buildData, contains("'level': _selectedLevel?.name ?? ''"));
      expect(buildData, contains("'entityType': _selectedEntityType"));
      expect(buildData, contains('_appLogs.map((item) => item.toJson()).toList()'));
      expect(buildData, contains('_auditLogs.map((item) => item.toJson()).toList()'));
    },
  );

  test(
    'all diagnostics export fetches the full matching dataset and report metadata',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final download = _method(source, 'Future<void> _downloadAllData()');
      final buildAll = _method(source, 'Future<String> _buildAllData()');

      expect(download, contains('final data = await _buildAllData()'));
      expect(download, contains('ventio_diagnostics_all_'));
      expect(download, contains("tr.text('all_diagnostics_downloaded')"));
      expect(buildAll, contains('limit: 1000000'));
      expect(buildAll, contains("'summary':"));
      expect(buildAll, contains('MaintenanceService(widget.store).runHealthCheck(deep: false)'));
      expect(buildAll, contains("'logCounts': <String, dynamic>{"));
      expect(buildAll, contains("'technicalLogs': appLogs.map((item) => item.toJson()).toList()"));
      expect(buildAll, contains("'auditLogs': auditLogs.map((item) => item.toJson()).toList()"));
      expect(buildAll, contains("'localDatabaseKeys': LocalDatabaseService.keys()"));
    },
  );

  test(
    'old technical log cleanup refreshes and reports the cleanup result',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final cleanup = _method(source, 'Future<void> _cleanupOldLogs()');

      expect(cleanup, contains('final deletedApp = await AppLogger.cleanup()'));
      expect(cleanup, contains('await _refresh()'));
      expect(cleanup, contains("'count': deletedApp"));
      expect(cleanup, contains("'days': 14"));
      expect(cleanup, contains("'old_technical_logs_removed'"));
    },
  );

  test(
    'clearing technical logs passes the important-log policy and refreshes',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final clear = _method(
        source,
        'Future<void> _clearTechnicalLogs({bool includeImportant = true})',
      );

      expect(clear, contains('AppLogger.deleteAll(includeImportant: includeImportant)'));
      expect(clear, contains('await _refresh()'));
      expect(clear, contains("'all_technical_logs_cleared'"));
      expect(clear, contains("'non_important_technical_logs_cleared'"));
    },
  );

  test(
    'audit integrity verification reports valid and invalid chain results',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final verify = _method(source, 'Future<void> _verifyAuditIntegrity()');

      expect(verify, contains('final result = await AuditLogger.verifyIntegrity()'));
      expect(verify, contains('result.ok'));
      expect(verify, contains("'audit_integrity_ok'"));
      expect(verify, contains("'audit_integrity_failed'"));
      expect(verify, contains("'count': result.checkedRows"));
      expect(verify, contains("'id': result.firstInvalidId"));
    },
  );

  test(
    'startup timing report copy routes generated text through clipboard',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final copy = _method(source, 'Future<void> _copyStartupTimingReport()');

      expect(copy, contains('StartupTimingService.buildTextReport()'));
      expect(copy, contains('Clipboard.setData(ClipboardData(text: report))'));
      expect(copy, contains("tr.text('startup_timing_report_copied')"));
    },
  );

  test(
    'startup timing report save handles cancellation and confirms success',
    () {
      final source = _library('lib/features/maintenance/diagnostics_page.dart');
      final save = _method(source, 'Future<void> _saveStartupTimingReport()');

      expect(save, contains('StartupTimingService.saveTextReport()'));
      expect(save, contains('savedPath == null || savedPath.isEmpty'));
      expect(save, contains("tr.text('startup_timing_report_not_saved')"));
      expect(save, contains("tr.format('startup_timing_report_saved', {'path': savedPath})"));
    },
  );
}
