import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'manual update check restores a matching download and clears stale installer state',
    () {
      final source = _library(
        'lib/features/settings/settings_page_update_widgets.dart',
      );
      final check = _method(source, 'Future<void> _check()');

      expect(check, contains('if (_checking) return'));
      expect(check, contains('final previousUpdate = _latest'));
      expect(check, contains('final latest = await _service.fetchLatest()'));
      expect(check, contains('_lastCheckedAt = DateTime.now()'));
      expect(check, contains('previousUpdate?.displayVersion != latest?.displayVersion'));
      expect(check, contains('if (latest == null || updateChanged)'));
      expect(check, contains('_service.getDownloadedInstallerPath(latest)'));
      expect(check, contains('_service.clearDownloadedUpdate()'));
      expect(check, contains("'could_not_check_updates'"));
      expect(check, contains('finally'));
      expect(check, contains('_checking = false'));
    },
  );

  test(
    'manual update download guards state, reports progress, and clears failed downloads',
    () {
      final source = _library(
        'lib/features/settings/settings_page_update_widgets.dart',
      );
      final download = _method(source, 'Future<void> _downloadUpdate()');

      expect(download, contains('if (update == null || !_hasUpdate) return'));
      expect(download, contains('if (_isBusy) return'));
      expect(download, contains('onProgress: (value)'));
      expect(download, contains('registerCancel: (cancel) => _cancelDownload = cancel'));
      expect(download, contains('_downloadedInstallerPath = installerPath'));
      expect(download, contains("'update_downloaded'"));
      expect(download, contains("error.toString().contains('Update download cancelled')"));
      expect(download, contains('await _service.clearDownloadedUpdate()'));
      expect(download, contains("tr.format('update_failed'"));
    },
  );

  test(
    'cancelling update download invokes the registered cancellation and resets progress state',
    () {
      final source = _library(
        'lib/features/settings/settings_page_update_widgets.dart',
      );
      final cancel = _method(source, 'Future<void> _cancelDownloadUpdate()');

      expect(cancel, contains('if (!_downloading) return'));
      expect(cancel, contains('final cancel = _cancelDownload'));
      expect(cancel, contains('cancel?.call()'));
      expect(cancel, contains('await _service.clearDownloadedUpdate()'));
      expect(cancel, contains('_downloading = false'));
      expect(cancel, contains('_downloadProgress = null'));
      expect(cancel, contains('_statusKey = _hasUpdate ?'));
    },
  );

  test(
    'installing an update requires a saved installer path and handles launch failure',
    () {
      final source = _library(
        'lib/features/settings/settings_page_update_widgets.dart',
      );
      final ready = _method(source, 'Future<void> _installReadyUpdate()');
      final install = _method(source, 'Future<void> _installUpdate()');

      expect(ready, contains('await _installUpdate()'));
      expect(install, contains('if (installerPath == null || installerPath.trim().isEmpty || _installing)'));
      expect(install, contains('await _service.launchInstaller(installerPath)'));
      expect(install, contains('Future<void>.delayed(const Duration(milliseconds: 500))'));
      expect(install, contains('SystemNavigator.pop()'));
      expect(install, contains("tr.format('update_failed'"));
      expect(install, contains('_installing = false'));
    },
  );

  test(
    'Windows release download handles catalogue errors and downloads only the selected release',
    () {
      final source = _library(
        'lib/features/security/login_gate_page_methods_02.dart',
      );
      final show = _method(source, 'Future<void> _showWindowsInstallerReleases()');

      expect(show, contains('WindowsReleaseCatalogService().fetchReleases()'));
      expect(show, contains('catch (e)'));
      expect(show, contains('releases = const <WindowsReleaseItem>[]'));
      expect(show, contains("tr.text('no_windows_installers_found')"));
      expect(show, contains("tr.text('could_not_load_windows_installers')"));
      expect(show, contains('itemCount: releases.length'));
      expect(show, contains('_releaseSubtitle(tr, item)'));
      expect(show, contains('WindowsReleaseCatalogService().download(item)'));
    },
  );

  test(
    'startup update check runs only in supported release builds and restores or clears cached installer state',
    () {
      final source = _library('lib/app_split_02.dart');
      final check = _method(source, 'Future<void> _checkForUpdates()');

      expect(check, contains('if (!kReleaseMode || !_updateService.isSupported || _checkingForUpdate)'));
      expect(check, contains('await _updateService.checkForUpdate()'));
      expect(check, contains('previousUpdate?.displayVersion != update?.displayVersion'));
      expect(check, contains('_downloadedInstallerPath = null'));
      expect(check, contains('_updateService.getDownloadedInstallerPath(update)'));
      expect(check, contains('_updateService.clearDownloadedUpdate()'));
      expect(check, contains('catch (_)'));
      expect(check, contains('finally'));
      expect(check, contains('_checkingForUpdate = false'));
    },
  );
}
