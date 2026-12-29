/// Runs mutations one at a time while allowing each caller to observe errors.
///
/// A failed mutation does not block later queued work.
class SerializedMutationQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() mutation) {
    final result = _tail.then<T>((_) => mutation());
    _tail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return result;
  }
}
