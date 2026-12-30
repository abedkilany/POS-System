import 'dart:convert';

import 'local_database_service.dart';
import 'windows_release_catalog.dart';
import 'windows_release_validation.dart';

/// Stores only app-owned evidence that a validated release handoff was
/// accepted by its provider. It does not report external download completion.
class WindowsReleaseHandoffReceiptService {
  static const storageKey = 'windows_release_handoff_receipt_v1';

  static Future<void> recordAccepted(
    WindowsReleaseItem item, {
    DateTime? recordedAtUtc,
  }) async {
    final uri = validatedWindowsReleaseUri(name: item.name, url: item.url);
    if (uri == null) {
      throw ArgumentError.value(item, 'item', 'Invalid Windows release metadata.');
    }
    await LocalDatabaseService.setString(
      storageKey,
      jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'name': item.name.trim(),
        'url': uri.toString(),
        'dispatchResult': 'accepted',
        'externalTransferCompletionObserved': false,
        'recordedAtUtc':
            (recordedAtUtc ?? DateTime.now().toUtc()).toUtc().toIso8601String(),
      }),
    );
  }
}
