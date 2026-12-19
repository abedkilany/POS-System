import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'maintenance health check forwards depth and records the displayed run state',
    () {
      final source = _library(
        'lib/features/maintenance/maintenance_page_split_02.dart',
      );
      final refresh = _method(source, 'Future<void> _refresh({bool deep = false})');

      expect(refresh, contains('setState(() => _loading = true)'));
      expect(refresh, contains('_service.runHealthCheck(deep: deep)'));
      expect(refresh, contains('if (!mounted) return'));
      expect(refresh, contains('_summary = summary'));
      expect(refresh, contains('_loading = false'));
      expect(refresh, contains('_lastRunWasDeep = deep'));
    },
  );

  test(
    'product cost repair requires permission and confirmation and reports reconciliation separately',
    () {
      final source = _library(
        'lib/features/maintenance/maintenance_page_split_02.dart',
      );
      final repair = _method(source, 'Future<void> _repairProductCosts()');

      expect(repair, contains('if (_costRepairRunning || !widget.store.security.canManageMaintenance) return'));
      expect(repair, contains('showDialog<bool>'));
      expect(repair, contains('if (confirmed != true || !mounted) return'));
      expect(repair, contains('ProductCostRepairService(widget.store).repair()'));
      expect(repair, contains('await _refresh(deep: true)'));
      expect(repair, contains("'batches': result.repairedBatches"));
      expect(repair, contains("'products': result.rebuiltProducts"));
      expect(repair, contains("'unresolved': result.unresolvedBatches"));
      expect(repair, contains('result.inventoryReconciled'));
      expect(repair, contains('result.inventoryDifference.toStringAsFixed(2)'));
      expect(repair, contains('result.inventoryGlBalance.toStringAsFixed(2)'));
      expect(repair, contains('result.inventoryValuation.toStringAsFixed(2)'));
      expect(repair, contains('await _showCostRepairError(error, stackTrace)'));
      expect(repair, contains('finally'));
      expect(repair, contains('_costRepairRunning = false'));
    },
  );

  test(
    'Cash Phase 7 maintenance migration requires authorization and confirmation before reporting service results',
    () {
      final source = _library(
        'lib/features/maintenance/maintenance_page_split_02.dart',
      );
      final migration = _method(
        source,
        'Future<void> _runCashPhase7Migration()',
      );

      expect(migration, contains('if (_phase7Running || !widget.store.security.canManageMaintenance) return'));
      expect(migration, contains('showDialog<bool>'));
      expect(migration, contains('if (!confirmed || !mounted) return'));
      expect(migration, contains('_service.runCashPhase7Migration()'));
      expect(migration, contains("issue.severity == 'error'"));
      expect(migration, contains("issue.severity == 'warning'"));
      expect(migration, contains('report.legacyReceiptsFound'));
      expect(migration, contains('report.legacyPaymentsFound'));
      expect(migration, contains('report.vouchersCreated'));
      expect(migration, contains('report.allocationsCreated'));
      expect(migration, contains('report.invoiceEntriesCreated'));
      expect(migration, contains('report.voucherEntriesCreated'));
      expect(migration, contains('report.ledgerRowsCreated'));
      expect(migration, contains('report.paymentCachesRebuilt'));
      expect(migration, contains('if (mounted) await _refresh(deep: true)'));
      expect(migration, contains("tr.format('phase7_failed'"));
      expect(migration, contains('_phase7Running = false'));
    },
  );
}
