import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/shortcuts/app_shortcuts.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 repeating the same shortcut update preserves one setting value', () async {
    await support.readyPhase5SqliteStore();
    final edited = SaleShortcutSettings.defaults().copyWithSaleActionKey(
      SaleShortcutAction.searchProduct,
      'F6',
    );

    await edited.save();
    final firstWrite = LocalDatabaseService.getString(SaleShortcutSettings.storageKey);
    await edited.save();
    final replayedWrite = LocalDatabaseService.getString(SaleShortcutSettings.storageKey);

    expect(firstWrite, isNotNull);
    expect(replayedWrite, firstWrite);
    expect(
      SaleShortcutSettings.load().keyForSaleAction(SaleShortcutAction.searchProduct),
      'F6',
    );
  });
}
