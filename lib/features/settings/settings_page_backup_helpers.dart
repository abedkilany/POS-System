part of 'settings_page.dart';

bool _looksLikeZip(List<int> bytes) {
  return bytes.length >= 4 &&
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      bytes[2] == 0x03 &&
      bytes[3] == 0x04;
}

Future<String?> _requestBackupPassword(BuildContext context) async {
  final tr = AppLocalizations.of(context);
  final controller = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr.text('enter_password')),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(labelText: tr.text('backup_password')),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr.text('cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(tr.text('continue')),
          ),
        ],
      ),
    );
  } finally {
    controller.dispose();
  }
}

final Map<ApplicationSession, Future<UnifiedSyncResult?>>
    _inFlightHostSnapshotPublication =
    <ApplicationSession, Future<UnifiedSyncResult?>>{};

Future<UnifiedSyncResult?> _publishImportedSnapshotToDirectIfNeeded(
  ApplicationSession store, {
  Future<UnifiedSyncResult> Function()? runActiveSync,
}) async {
  final identity = store.runtime.identity;
  final direct = DirectSyncSettings.load();
  if (!identity.isHost ||
      !identity.isDirectEnabled ||
      identity.activeSyncTransportNormalized != 'direct' ||
      !direct.isConfigured) {
    return null;
  }

  final active = _inFlightHostSnapshotPublication[store];
  if (active != null) {
    return active;
  }

  final operation = () async {
    SyncDiagnosticsLog.add(
      '[SYNC_TRACE] backupImport:activeDirectHostSyncInvoked store=${identity.storeId} branch=${identity.branchId}',
    );
    try {
      final result = await (runActiveSync ??
          () => UnifiedSyncFactory.activeEngine(store).syncNow())();
      if (!result.ok) {
        throw StateError(result.message);
      }
      // Direct Host snapshots are served to peers; the Host does not push as a
      // Client. The adapter currently returns before listener startup resolves,
      // so this records only that syncNow returned, not listener readiness or
      // remote peer readback/acknowledgement.
      SyncDiagnosticsLog.add(
        '[SYNC_TRACE] backupImport:activeDirectHostSyncReturned store=${identity.storeId} branch=${identity.branchId}',
      );
      return result;
    } catch (error) {
      SyncDiagnosticsLog.add(
        '[SYNC_TRACE] backupImport:activeDirectHostFailed error=$error',
      );
      return UnifiedSyncResult(ok: false, message: error.toString());
    }
  }();
  _inFlightHostSnapshotPublication[store] = operation;
  try {
    return await operation;
  } finally {
    if (identical(_inFlightHostSnapshotPublication[store], operation)) {
      _inFlightHostSnapshotPublication.remove(store);
    }
  }
}
