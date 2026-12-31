// T02 targeted integration: 47b10504dc62840bee09c381652d6c0a22baf6c4
// Original witness: test/runtime_audit_t01c_m01_w2_quotation_repeat_calculation_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/sales/quotations_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);


  testWidgets(
    'quotation product adding is disabled without quotation management permission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const id = 'm01-w2-quotation-viewer';
      final grants = <AppPermission>{AppPermission.salesView};
      await store.security.applySessionUser(
        activeUser: AppUser(
          id: id,
          fullName: 'M01 W2 quotation viewer',
          username: id,
          roleId: 'm01-w2-quotation-viewer-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W2 quotation viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewQuotations, isTrue);
      expect(store.security.canManageQuotations, isFalse);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));
      final newQuotation = find.byTooltip(tr.text('new_quotation'));
      expect(newQuotation, findsOneWidget);
      expect(tester.widget<IconButton>(newQuotation).onPressed, isNull);
      final newQuotationFab = find.widgetWithText(
        FloatingActionButton,
        tr.text('new_quotation'),
      );
      expect(newQuotationFab, findsOneWidget);
      expect(
        tester.widget<FloatingActionButton>(newQuotationFab).onPressed,
        isNull,
      );
      expect(find.byType(AlertDialog), findsNothing);
    },
  );
}
