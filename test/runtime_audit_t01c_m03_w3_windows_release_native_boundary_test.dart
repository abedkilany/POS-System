import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/windows_release_catalog.dart';

void main() {
  test(
    'M03 native Windows release catalog exposes no installer artifact',
    () async {
      final service = WindowsReleaseCatalogService();

      final releases = await service.fetchReleases();
      const selected = WindowsReleaseItem(
        name: 'M03-selected-installer.exe',
        url: '/releases/windows/M03-selected-installer.exe',
      );

      expect(releases, isEmpty);
      expect(() => service.download(selected), returnsNormally);
    },
  );
}
