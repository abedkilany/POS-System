import 'dart:convert';

typedef QuickProductPagesPersist = Future<void> Function(String snapshot);
typedef QuickProductPagesRevisionReader = int Function();
typedef QuickProductPagesSnapshotEncoder = String Function(
    String snapshot, int revision);

class QuickProductPagesConflict implements Exception {
  const QuickProductPagesConflict({
    required this.expectedRevision,
    required this.actualRevision,
  });

  final int expectedRevision;
  final int actualRevision;

  @override
  String toString() =>
      'Quick product pages changed in another editor. Reload before saving.';
}

/// Serializes snapshots written to the shared quick-product preference key.
class SerializedQuickProductPagesWriter {
  SerializedQuickProductPagesWriter(
    this._persist, {
    QuickProductPagesRevisionReader? readRevision,
    QuickProductPagesSnapshotEncoder? encodeSnapshot,
  })  : _readRevision = readRevision,
        _encodeSnapshot = encodeSnapshot;

  final QuickProductPagesPersist _persist;
  final QuickProductPagesRevisionReader? _readRevision;
  final QuickProductPagesSnapshotEncoder? _encodeSnapshot;
  Future<void> _tail = Future<void>.value();
  int _revision = 0;

  Future<void> save(String snapshot) async {
    await saveVersioned(snapshot);
  }

  Future<int> saveVersioned(String snapshot, {int? expectedRevision}) {
    final write = _tail.then((_) async {
      final actualRevision = _readRevision?.call() ?? _revision;
      if (expectedRevision != null && expectedRevision != actualRevision) {
        throw QuickProductPagesConflict(
          expectedRevision: expectedRevision,
          actualRevision: actualRevision,
        );
      }
      final nextRevision = actualRevision + 1;
      await _persist(
        _encodeSnapshot?.call(snapshot, nextRevision) ?? snapshot,
      );
      _revision = nextRevision;
      return nextRevision;
    });
    // A failed write must not prevent a later, newer snapshot from being saved.
    _tail = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return write;
  }

  static int revisionFromStoredSnapshot(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 0;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['version'] == 2) {
        return (decoded['revision'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
    return 0;
  }

  static String encodeStoredSnapshot(String snapshot, int revision) {
    return jsonEncode(<String, Object?>{
      'version': 2,
      'revision': revision,
      'pages': jsonDecode(snapshot),
    });
  }
}
