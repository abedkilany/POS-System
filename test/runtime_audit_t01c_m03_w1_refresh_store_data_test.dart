import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets('main shell refresh reloads externally changed store data',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-refresh-product',
        name: 'before refresh',
        code: 'M03-REFRESH',
        price: 12,
        cost: 7,
        stock: 4,
        category: 'M03 refresh fixture',
      ),
    );
    await fixture.database.customStatement(
      'UPDATE products SET name = ? WHERE id = ?',
      <Object?>['after refresh', 'm03-w1-refresh-product'],
    );
    expect(fixture.store.catalog.products.single.name, 'before refresh');

    m03UseWideView(tester);
    await tester.pumpWidget(m03App(
      MainShell(
        store: fixture.store,
        onLocaleChanged: (_) {},
        onThemeModeChanged: (_) {},
        themeMode: ThemeMode.light,
      ),
    ));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
    await tester.tap(find.byTooltip(tr.text('refresh')));
    await tester.pumpAndSettle();

    final persisted = await fixture.database.customSelect(
      "SELECT name FROM products WHERE id = 'm03-w1-refresh-product'",
    ).getSingle();
    expect(find.byType(MainShell), findsOneWidget);
    expect(fixture.store.catalog.products.single.name, 'after refresh');
    expect(persisted.read<String>('name'), 'after refresh');
  });
}
