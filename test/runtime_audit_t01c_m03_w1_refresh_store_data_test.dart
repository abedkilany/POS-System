import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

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

  testWidgets('products viewer can refresh changed store data', (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-refresh-viewer-product',
        name: 'before viewer refresh',
        code: 'M03-REFRESH-VIEWER',
        price: 9,
        cost: 4,
        stock: 2,
        category: 'M03 refresh fixture',
      ),
    );
    await fixture.database.customStatement(
      'UPDATE products SET name = ? WHERE id = ?',
      <Object?>['after viewer refresh', 'm03-w1-refresh-viewer-product'],
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-products-viewer',
        fullName: 'M03 products viewer',
        username: 'm03-w1-products-viewer',
        passwordHash: '',
        roleId: 'm03-w1-products-viewer',
      ),
      currentRole: 'm03-w1-products-viewer',
      permissions: const <String>{AppPermission.productsView},
      rememberLogin: false,
    );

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

    expect(fixture.store.catalog.products.single.name, 'after viewer refresh');
  });
}
