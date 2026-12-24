import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test('startup timing report save reaches its file-writing success path', () {
    final page = readDartLibrarySource(
      'lib/features/maintenance/diagnostics_page.dart',
    );
    final service = readDartFileSource(
      'lib/core/services/startup_timing_service.dart',
    );
    final io = readDartFileSource(
      'lib/core/services/startup_timing_service_io.dart',
    );
    final save = extractDartMethodSource(
      page,
      'Future<void> _saveStartupTimingReport()',
    );
    final serviceSave = extractDartMethodSource(
      service,
      'static Future<String?> saveTextReport()',
    );
    final write = extractDartMethodSource(
      io,
      'Future<String?> saveTextReport(String content)',
    );

    expect(save, contains('StartupTimingService.saveTextReport()'));
    expect(save, contains("tr.format('startup_timing_report_saved'"));
    expect(serviceSave, contains('impl.saveTextReport(buildTextReport())'));
    expect(write, contains("'startup_reports'"));
    expect(write, contains(r"'startup_timing_$timestamp.txt'"));
    expect(write, contains('await file.writeAsString(content)'));
    expect(write, contains('return file.path'));
  });
}
