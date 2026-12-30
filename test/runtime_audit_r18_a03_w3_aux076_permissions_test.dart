import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _method(String path, String declarationPrefix) => extractDartMethodSource(
      readDartLibrarySource(path),
      declarationPrefix,
    );

void main() {
  test('monitoring gates remote repair and local adoption on syncManage', () {
    final settingsRepair = _method(
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'Future<bool> _repairLegacyDirectDeviceLinks(',
    );
    final settingsAdopt = _method(
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'Future<void> _adoptDirectRegistryDevices(',
    );
    final sectionRepair = _method(
      'lib/features/shared/sync_monitoring_section_split_01.dart',
      'Future<bool> _repairLegacyDirectDeviceLinks(',
    );
    final sectionAdopt = _method(
      'lib/features/shared/sync_monitoring_section_split_01.dart',
      'Future<void> _adoptDirectRegistryDevices(',
    );

    expect(settingsRepair, contains('hasPermission(AppPermission.syncManage)'));
    expect(settingsAdopt, contains('hasPermission(AppPermission.syncManage)'));
    expect(sectionRepair, contains('hasPermission(AppPermission.syncManage)'));
    expect(sectionAdopt, contains('hasPermission(AppPermission.syncManage)'));
  });
}
