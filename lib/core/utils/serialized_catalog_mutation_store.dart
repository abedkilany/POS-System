import 'dart:async';

import 'serialized_mutation_queue.dart';

/// Serializes a catalog's load, edit, and persistence steps across consumers.
///
/// Loading inside the queue is part of the contract: each caller edits the
/// latest durable catalog snapshot instead of saving a stale dialog copy.
class SerializedCatalogMutationStore {
  final SerializedMutationQueue _queue = SerializedMutationQueue();

  Future<TResult> run<TState, TResult>({
    required FutureOr<TState> Function() load,
    required FutureOr<TResult> Function(TState state) edit,
    required FutureOr<void> Function(TState state, TResult result) save,
  }) =>
      _queue.run<TResult>(() async {
        final state = await load();
        final result = await edit(state);
        await save(state, result);
        return result;
      });
}
