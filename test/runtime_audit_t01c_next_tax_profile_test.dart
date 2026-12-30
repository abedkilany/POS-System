import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/store_profile.dart';
import 'package:ventio/models/tax_profile.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'ACC-016 mounted VAT and profile edits replay committed intent without duplicate audit or outbox',
    (tester) async {
      m03UseWideView(tester);
      final database = LostCommitResponseDatabase();
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(databaseOverride: database),
      ))!;
      await tester.pumpWidget(
        m03App(Scaffold(body: AccountingPage(store: fixture.store))),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      final administration = find.widgetWithText(Tab, 'Administration');
      await tester.ensureVisible(administration);
      await tester.tap(administration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(Tab, tr.text('settings')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Future<StoreProfile> durableProfile() async {
        final row = await database
            .customSelect(
              "SELECT value FROM settings WHERE key = 'store_profile_v5'",
            )
            .getSingle();
        return StoreProfile.fromJson(
          jsonDecode(row.read<String>('value')) as Map<String, dynamic>,
        );
      }

      Future<List<String>> receipts() async =>
          (await database
                  .customSelect(
                    "SELECT key FROM settings WHERE key LIKE 'tax_configuration_receipt_v1_%' ORDER BY key",
                  )
                  .get())
              .map((row) => row.read<String>('key'))
              .toList();
      Future<List<String>> profileEvents() async =>
          (await database
                  .customSelect(
                    "SELECT id FROM sync_events WHERE entity_type = 'store_profile' ORDER BY id",
                  )
                  .get())
              .map((row) => row.read<String>('id'))
              .toList();
      Future<List<String>> taxAudit() async =>
          (await database
                  .customSelect(
                    "SELECT id FROM accounting_audit_log WHERE action = 'update_setting' AND entity_id = 'default_vat_rate_percent' ORDER BY id",
                  )
                  .get())
              .map((row) => row.read<String>('id'))
              .toList();

      final beforeEvents = await profileEvents();
      final beforeAudit = await taxAudit();
      final vat = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('vat_rate_percent'),
      );
      await tester.ensureVisible(vat);
      await tester.enterText(vat, '13.75');
      final save = find.widgetWithText(FilledButton, tr.text('save')).first;
      database.dropNextResult = true;
      await tester.tap(save);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Fixture discarded committed result'),
        findsOneWidget,
      );
      final eventsAfterVat = await profileEvents();
      final auditAfterVat = await taxAudit();
      final vatReceipt = await receipts();
      expect(eventsAfterVat, hasLength(beforeEvents.length + 1));
      expect(auditAfterVat, hasLength(beforeAudit.length + 1));
      expect(vatReceipt, hasLength(1));
      expect(
        (await durableProfile()).taxProfiles
            .singleWhere((profile) => profile.id == TaxProfile.standardId)
            .ratePercent,
        13.75,
      );

      final retry = find.widgetWithText(SnackBarAction, tr.text('retry'));
      await tester.tap(retry);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(await profileEvents(), eventsAfterVat);
      expect(await taxAudit(), auditAfterVat);
      expect(await receipts(), vatReceipt);
      expect(await AccountingService.readDefaultVatRatePercent(), 13.75);

      final dropdown = find.byType(DropdownButtonFormField<String>);
      final active = fixture.store.runtime.profile.taxProfiles.firstWhere(
        (profile) =>
            profile.isActive &&
            profile.id != (fixture.store.runtime.profile.defaultTaxProfileId),
      );
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      database.dropNextResult = true;
      await tester.tap(find.text('${active.name} (${active.code})').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.textContaining('Fixture discarded committed result'),
        findsOneWidget,
      );
      final eventsAfterProfile = await profileEvents();
      final receiptsAfterProfile = await receipts();
      expect(eventsAfterProfile, hasLength(eventsAfterVat.length + 1));
      expect(receiptsAfterProfile, hasLength(2));
      expect((await durableProfile()).defaultTaxProfileId, active.id);
      await tester.tap(retry);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(await profileEvents(), eventsAfterProfile);
      expect(await receipts(), receiptsAfterProfile);
      expect(await taxAudit(), auditAfterVat);
      expect(fixture.store.runtime.profile.defaultTaxProfileId, active.id);
    },
  );
}
