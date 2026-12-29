# A03 W3-12 — SET-008.concurrency

- **Result:** PARTIAL / NOT_RUN. The exact settings caller and store boundary
  are covered by a focused full-profile witness. UI-level overlap, field merge,
  and downstream number generation remain unproved.
- **Exact route and fields:** The document settings section starts
  `_editDocumentNumbering(context, profile)` from the rendered runtime profile
  (`lib/features/settings/settings_page_sections.dart:317-356`). The editor
  initializes five controllers from `invoicePrefix`, `quotePrefix`,
  `purchasePrefix`, `deliveryNotePrefix`, and `returnPrefix`, and constructs a
  complete `DocumentNumberingSettings`, defaulting each empty input to its
  source default (`lib/features/settings/settings_page_financial_actions.dart:574-668`).
  The result is installed as `profile.copyWith(documentNumbering: result)` and
  saved through `_saveOrganizationProfile`, so separate open dialogs can
  submit full profiles copied from stale snapshots.
- **Store and consumer trace:** `updateStoreProfile` serializes profile writes,
  checks actor/store context, and transactionally writes the full profile plus
  a `store_profile` sync event (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-415`).
  The profile model serializes all five prefixes
  (`lib/models/store_profile_split_01.dart:177-222`; profile JSON field in
  `lib/models/store_profile_split_02.dart:485`). Search of non-settings `lib`
  callers found no document-number generation consumer reading these prefixes;
  current source shows model persistence and the Settings display only. This
  task therefore makes no downstream invoice/order numbering claim.
- **Immutable historical selector:** `AUD-T01C-W14-SET-008-C-01` maps to
  `test/runtime_audit_w14_store_currency_test.dart:491-544`, commit
  `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`, as recorded in
  `docs/runtime-audit/t01c-evidence-repair/reevaluations.json:13883-13905`.
  It races profile A, whose document numbering changes `invoicePrefix` to
  `CON-A-`, with profile B, which changes country from the same initial
  profile. After reload it checks the A/B branch's invoice prefix and selected
  companion fields. It does not assert the other four numbering fields or the
  entire serialized winner, and its grouped selector is not a dialog-level
  interaction.
- **Focused witness:**
  `test/runtime_audit_r17_a03_w3_set008_concurrency_test.dart` dispatches two
  full profile snapshots with distinct receipt IDs and different values in
  all five numbering fields, reloads, and asserts both the runtime profile and
  durable `store_profile_v5` exactly match one entire A or B profile. It is
  authored and NOT_RUN; it tests the store boundary, not two open Flutter
  dialogs.
- **Conclusion/limit:** The store path persists one complete winning snapshot
  under overlapping calls. It does not merge independently changed fields or
  protect a newer profile from a stale dialog snapshot. The source does not
  specify whether last serialized full-profile replacement is the intended
  conflict policy, and no downstream consumer use was found.
- **Continuation point:** If concurrent dialogs should preserve both edits,
  add revision-aware or field-scoped document-numbering persistence and
  exercise two editors opened from one initial profile. If prefixes should
  drive document generation, identify and connect the intended number
  allocator before testing its behavior. Otherwise retain the current full
  profile winner contract and verify the actual UI route when UI execution is
  authorized.
