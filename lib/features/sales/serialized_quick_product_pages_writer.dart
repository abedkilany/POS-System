typedef QuickProductPagesPersist = Future<void> Function(String snapshot);

/// Serializes snapshots written to the shared quick-product preference key.
class SerializedQuickProductPagesWriter {
  SerializedQuickProductPagesWriter(this._persist);

  final QuickProductPagesPersist _persist;
  Future<void> _tail = Future<void>.value();

  Future<void> save(String snapshot) {
    final write = _tail.then((_) => _persist(snapshot));
    // A failed write must not prevent a later, newer snapshot from being saved.
    _tail = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return write;
  }
}
