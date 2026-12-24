import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/database/database_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

const _fixtureKey = 'm03_typed_row_boundary_v1';
const _fixtureRow = <String, Object?>{
  'id': 'm03-typed-row-1',
  'count': 7,
  'label': 'M03 typed row',
};

Widget _databaseApp(M03Fixture fixture) =>
    m03App(Scaffold(body: DatabasePage(store: fixture.store)));

Future<void> _unlockDatabase(WidgetTester tester) async {
  final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
  final dialog = find.byType(AlertDialog);
  await tester.enterText(
    find.descendant(of: dialog, matching: find.byType(TextField)),
    M03Fixture.ownerPassword,
  );
  final route = ModalRoute.of(tester.element(dialog))!;
  await tester.runAsync(() async {
    await tester.tap(find.widgetWithText(FilledButton, tr.text('unlock')));
    final timer = Stopwatch()..start();
    while (route.isCurrent && timer.elapsed < const Duration(seconds: 10)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(route.isCurrent, isFalse);
  });
  await tester.pumpAndSettle();
}

Future<M03Fixture> _openRowFixture() async {
  final fixture = await M03Fixture.open();
  await LocalDatabaseService.setString(
    _fixtureKey,
    jsonEncode(<Map<String, Object?>>[_fixtureRow]),
  );
  return fixture;
}

Future<void> _selectFixtureTable(WidgetTester tester) async {
  await tester.tap(find.text(_fixtureKey).last);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('typed row cell rejects an invalid integer without changing the row',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openRowFixture))!;
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlockDatabase(tester);
    await _selectFixtureTable(tester);
    final before = await LocalDatabaseService.getString(_fixtureKey);

    await tester.tap(find.descendant(
      of: find.byType(DataTable),
      matching: find.text('7'),
    ));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'not-an-integer',
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
    await tester.pumpAndSettle();

    final after = await LocalDatabaseService.getString(_fixtureKey);
    expect(after, before);
    expect(jsonDecode(after!) as List<dynamic>, [
      {'id': 'm03-typed-row-1', 'count': 7, 'label': 'M03 typed row'},
    ]);
  });

  testWidgets('database viewer cannot open the typed row editor action',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openRowFixture))!;
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    await _unlockDatabase(tester);
    await _selectFixtureTable(tester);
    final before = await LocalDatabaseService.getString(_fixtureKey);

    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-typed-row-viewer',
        fullName: 'M03 typed row viewer',
        username: 'm03-typed-row-viewer',
        passwordHash: '',
        roleId: 'm03-typed-row-viewer',
      ),
      currentRole: 'm03-typed-row-viewer',
      permissions: const <String>{AppPermission.databaseView},
      rememberLogin: false,
    );
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();

    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    expect(fixture.store.security.canManageDatabase, isFalse);
    final edit = tester.widget<IconButton>(
      find.byTooltip(tr.text('edit_record')).first,
    );
    expect(edit.onPressed, isNull);
    expect(await LocalDatabaseService.getString(_fixtureKey), before);
  });

  testWidgets('typed row edit writes its database audit record',
      (tester) async {
    m03UseWideView(tester);
    final fixture = (await tester.runAsync(_openRowFixture))!;
    await tester.pumpWidget(_databaseApp(fixture));
    await tester.pumpAndSettle();
    final tr = AppLocalizations.of(tester.element(find.byType(DatabasePage)));
    await _unlockDatabase(tester);
    await _selectFixtureTable(tester);

    expect(
      await tester.runAsync(() => fixture.store.security.authorizeSensitiveAction(
            action: SensitiveAction.databaseDestructive,
            password: M03Fixture.ownerPassword,
          )),
      isTrue,
    );
    await tester.tap(find.descendant(
      of: find.byType(DataTable),
      matching: find.text('M03 typed row'),
    ));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(of: dialog, matching: find.byType(TextField)),
      'M03 edited row',
    );
    await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
    await tester.pumpAndSettle();

    final saved = await LocalDatabaseService.getString(_fixtureKey);
    expect(jsonDecode(saved!) as List<dynamic>, [
      {'id': 'm03-typed-row-1', 'count': 7, 'label': 'M03 edited row'},
    ]);
    final audit = await fixture.database.customSelect(
      "SELECT details FROM audit_logs WHERE action = 'raw_write' "
      "AND entity_type = 'database'",
    ).getSingle();
    expect(audit.read<String>('details'), 'key=$_fixtureKey');
  });
}
