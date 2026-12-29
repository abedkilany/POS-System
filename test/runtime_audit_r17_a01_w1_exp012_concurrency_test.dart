import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/utils/serialized_catalog_mutation_store.dart';

void main() {
  test(
    'overlapping expense catalog writers reload and preserve both serialized edits',
    () async {
      final manager = SerializedCatalogMutationStore();
      final durable = <String, String>{'expense_categories_master_v1': '[]'};
      final firstEntered = Completer<void>();
      final releaseFirst = Completer<void>();
      var secondEntered = false;

      Future<void> addCategory(String name, {bool pause = false}) =>
          manager.run<List<String>, void>(
            load: () =>
                (jsonDecode(durable['expense_categories_master_v1']!) as List)
                    .cast<String>(),
            edit: (categories) async {
            if (name == 'R17 first') {
              firstEntered.complete();
              if (pause) await releaseFirst.future;
            }
            if (name == 'R17 second') secondEntered = true;
            categories.add(name);
            await Future<void>.delayed(Duration.zero);
          },
            save: (categories, _) async {
            durable['expense_categories_master_v1'] =
                jsonEncode(categories);
            },
          );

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
    final manager = SerializedCatalogMutationStore();
    await expectLater(
      manager.run<List<String>, void>(
        load: () => <String>[],
        edit: (_) async => throw StateError('injected write failure'),
        save: (_, __) async {},
      ),
      throwsStateError,
    );
    var completed = false;
    await manager.run<List<String>, void>(
      load: () => <String>[],
      edit: (_) async => completed = true,
      save: (_, __) async {},
    );
    expect(completed, isTrue);
  });
}
