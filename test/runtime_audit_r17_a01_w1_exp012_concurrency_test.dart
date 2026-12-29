import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/utils/serialized_mutation_queue.dart';

void main() {
  test(
    'overlapping expense catalog writers reload and preserve both serialized edits',
    () async {
      final queue = SerializedMutationQueue();
      final durable = <String, String>{'expense_categories_master_v1': '[]'};
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondEntered = false;

      Future<void> addCategory(String name, {bool pause = false}) =>
          queue.run<void>(() async {
            if (name == 'R17 first') {
              firstEntered.complete();
              if (pause) await releaseFirst.future;
            }
            if (name == 'R17 second') secondEntered = true;
            final categories = (jsonDecode(
              durable['expense_categories_master_v1']!,
            ) as List<dynamic>)
                .cast<String>();
            categories.add(name);
            await Future<void>.delayed(Duration.zero);
            durable['expense_categories_master_v1'] =
                jsonEncode(categories);
          });

      final first = addCategory('R17 first', pause: true);
      await firstEntered.future;
      final second = addCategory('R17 second');
      expect(secondEntered, isFalse);

      releaseFirst.complete();
      await Future.wait<void>(<Future<void>>[first, second]);

      expect(
        jsonDecode(durable['expense_categories_master_v1']!) as List<dynamic>,
        <String>['R17 first', 'R17 second'],
      );
    },
  );

  test('a failed catalog mutation does not strand later writers', () async {
    final queue = SerializedMutationQueue();
    await expectLater(
      queue.run<void>(() async => throw StateError('injected write failure')),
      throwsStateError,
    );
    var completed = false;
    await queue.run<void>(() async => completed = true);
    expect(completed, isTrue);
  });
}
