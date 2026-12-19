import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'store account overview and settings show cached identity and plan fields',
    () {
      final source = _library(
        'lib/features/account/store_account_dashboard_page.dart',
      );
      final overview = _method(
        source,
        'Widget _buildOverview(BuildContext context)',
      );
      final settings = _method(
        source,
        'Widget _buildAccountSettings(BuildContext context)',
      );
      final selection = _method(
        source,
        'Widget _pageForSelection(BuildContext context)',
      );

      expect(overview, contains('cache.storeName.trim().isEmpty'));
      expect(overview, contains('cache.storeSlug'));
      expect(overview, contains('cache.loginName.isEmpty'));
      expect(overview, contains('cache.username'));
      expect(overview, contains('status.toUpperCase()'));
      expect(overview, contains('_trialDaysLeft()'));
      expect(overview, contains('_formatDate(context, cache.trialEndsAt)'));
      expect(overview, contains('cache.devicesLimit?.toString()'));
      expect(overview, contains('cache.accountId'));
      expect(overview, contains('cache.storeId'));
      expect(overview, contains('cache.lastVerifiedAt'));
      expect(settings, contains('value: cache.loginName'));
      expect(settings, contains('value: cache.username'));
      expect(settings, contains('value: cache.subscriptionStatus'));
      expect(selection, contains('case 1:'));
      expect(selection, contains('return _buildAccountSettings(context)'));
      expect(selection, contains('return _buildOverview(context)'));
    },
  );

  test(
    'diagnostic report export uses the current summary and reports save outcomes',
    () {
      final source = _library(
        'lib/features/maintenance/maintenance_page_split_02.dart',
      );
      final export = _method(source, 'Future<void> _exportDiagnosticReport()');

      expect(export, contains('final summary = _summary'));
      expect(export, contains('if (summary == null) return'));
      expect(export, contains('_service.buildDiagnosticReport(summary)'));
      expect(export, contains('summary.generatedAt'));
      expect(export, contains('ventio_technical_report_$timestamp.json'));
      expect(export, contains('downloadTextFile('));
      expect(export, contains('content: report'));
      expect(export, contains("tr.text('technical_report_saved')"));
      expect(export, contains("tr.text('file_save_cancelled')"));
      expect(export, contains("tr.text('could_not_save_technical_report')"));
    },
  );

  test(
    'Direct supplier save displays and copies the current synchronization trace',
    () {
      final source = _library('lib/features/suppliers/suppliers_page.dart');
      final save = _method(
        source,
        'Future<void> _openSupplierForm(BuildContext context,',
      );
      final trace = _method(
        source,
        'Future<void> _showDirectSupplierTrace(',
      );

      expect(save, contains('if (!widget.store.security.canManageSuppliers) return'));
      expect(save, contains("activeSyncTransportNormalized == 'direct'"));
      expect(save, contains('SyncDiagnosticsLog.clear()'));
      expect(save, contains('addOrUpdateSupplier(result)'));
      expect(save, contains('if (isDirect)'));
      expect(save, contains('_showDirectSupplierTrace(context, result)'));
      expect(trace, contains('SyncDiagnosticsLog.lines'));
      expect(trace, contains('SelectableText('));
      expect(trace, contains('SyncDiagnosticsLog.dump()'));
      expect(trace, contains('Clipboard.setData('));
      expect(trace, contains("tr.text('sync_trace_copied')"));
    },
  );
}
