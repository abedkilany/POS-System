import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/startup_timing_service.dart';
import 'package:ventio/features/maintenance/maintenance_page.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _MaintenanceReportPicker extends FilePicker {
  _MaintenanceReportPicker(this.destination);

  final String destination;
  final requests = <String>[];

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    requests.add(fileName ?? '');
    return destination;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'maintenance page exports its generated health report as readable JSON',
    (tester) async {
      final directory =
          await Directory.systemTemp.createTemp('m03-maintenance-report-');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });

      final output = File('${directory.path}/maintenance-report.json');
      final fixture = await m03OpenWidgetFixture(tester);
      m03UseWideView(tester);
      final picker = _MaintenanceReportPicker(output.path);
      m03UsePicker(picker);

      const marker = 'M03 maintenance report export marker';
      StartupTimingService.event(
        marker,
        category: 'm03_maintenance_report',
        details: 'report payload probe',
      );

      await tester.pumpWidget(m03App(MaintenancePage(store: fixture.store)));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(
        tester.element(find.byType(MaintenancePage)),
      );
      await tester.tap(find.text(tr.text('export_technical_report')));
      await tester.pumpAndSettle();

      final encoded = await tester.runAsync(() async {
        final timer = Stopwatch()..start();
        while (!output.existsSync() &&
            timer.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        if (!output.existsSync()) {
          throw StateError('The maintenance report file was not written.');
        }
        return output.readAsString();
      });
      final report = jsonDecode(encoded!) as Map<String, dynamic>;
      final maintenance = report['maintenance'] as Map<String, dynamic>;
      final startupTiming = report['startupTiming'] as Map<String, dynamic>;

      expect(picker.requests, hasLength(1));
      expect(picker.requests.single, startsWith('ventio_technical_report_'));
      expect(picker.requests.single, endsWith('.json'));
      expect(maintenance['platform'], isA<String>());
      expect(maintenance['database'], isA<Map<String, dynamic>>());
      expect(maintenance['counts'], isA<Map<String, dynamic>>());
      expect(maintenance['issues'], isA<List<dynamic>>());
      expect(startupTiming['records'], isA<List<dynamic>>());
      expect(
        (startupTiming['records'] as List<dynamic>).any(
          (record) => record['label'] == marker,
        ),
        isTrue,
      );
      expect(report['startupTimingSummary'], isA<Map<String, dynamic>>());
    },
  );
}
