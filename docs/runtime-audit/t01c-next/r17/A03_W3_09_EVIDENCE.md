# A03 W3-09 — SET-004.concurrency

- **Result:** PARTIAL / NOT_RUN. The source and witness cover overlapping
  store-profile writes and identify the UI stale-snapshot limit. No tests or UI
  were run.
- **Exact indexed caller:** Settings' Edit organization legal dialog receives
  a `StoreProfile` snapshot, seeds eight legal-detail controllers from it, and
  returns `profile.copyWith(...)` with the entered legal fields
  (`lib/features/settings/settings_page_organization_actions.dart:182-281`).
  `_saveOrganizationProfile` passes that full result into
  `_saveProfileIntent` (`:461-464`); SQLite callers get a request ID and call
  `store.runtime.updateStoreProfile(profile, requestId: requestId)`
  (`lib/features/settings/settings_page.dart:94-125`). There is no overlap
  guard in the legal dialog or save helper. Separate open dialogs can therefore
  retain separate stale `StoreProfile` bases.
- **Store boundary:** `updateStoreProfile` serializes work through
  `_serializeSyncMaintenance`, rechecks permission and actor/store identity,
  and commits the supplied full profile and corresponding `store_profile`
  event (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-415`).
  This prevents interleaved partial snapshots in the SQLite path. Since each
  caller supplies a whole profile, this does not merge independently edited
  fields: the last serialized profile can overwrite fields changed by the
  earlier profile.
- **Prior review reconciliation:** The immutable W14 selector
  `AUD-T01C-W14-SET-004-C-01` points to
  `test/runtime_audit_w14_store_currency_test.dart:491-544` at commit
  `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`. It races a full `profileA`
  containing `legalName: 'Concurrent Legal A'`, logo, branch, exchange rate,
  document numbering and invoice currency against `profileB` changing country.
  After reload it asserts a complete A or B winner, including legal name and
  the full affected fields. That evidence already maps SET-004, but combines
  seven selectors and establishes a complete last-snapshot result, not field
  merge semantics or two legal-dialog interactions.
- **Focused witness:**
  `test/runtime_audit_r17_a03_w3_set004_concurrency_test.dart` dispatches two
  distinct request IDs against full legal-profile snapshots, reloads, and
  compares the runtime and durable `store_profile_v5` JSON to one complete
  input snapshot. It is authored and NOT_RUN; it tests the store race rather
  than driving Flutter dialogs. The UI source mapping above is the explicit
  caller-path limitation.
- **Conclusion/limit:** Source and the W14/focused witnesses support serialized
  persistence of one complete profile snapshot. They do not establish
  field-level conflict resolution, prevent stale UI overwrite, or cover two
  concurrently open legal dialogs. Keep PARTIAL / NOT_RUN.
- **Continuation point:** If the contract requires preserving edits from both
  concurrent dialogs, add a revision check or field-scoped merge at the
  profile boundary and exercise two legal-detail callers from the same initial
  snapshot. Otherwise keep the currently observed serialized full-snapshot
  winner contract and verify through the controlled UI path when UI execution
  is authorized.
