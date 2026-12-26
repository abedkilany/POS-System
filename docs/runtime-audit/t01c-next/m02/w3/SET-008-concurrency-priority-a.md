# SET-008.concurrency — Priority A durable profile witness

## Current disposition

- **Requirement/owner/lane:** `SET-008.concurrency` / M02 / M02-W3
- **Current central row:** `PARTIAL / UNRESOLVED` at `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- **Proposed scoped disposition:** `PARTIAL / UNRESOLVED`; the witness below improves the durable profile snapshot postimage but does not establish a generated invoice-number consumer.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, or Actions command was run.

## Existing overlapping route

The existing selector `AUD-T01C-W14-SET-008-C-01` in `test/runtime_audit_w14_store_currency_test.dart:540-607` overlaps two full profile updates. Snapshot A sets invoice prefix `CON-A-` and several related fields; snapshot B changes country only. After `reloadAllAfterDatabaseChange()`, the assertions accept either complete A or complete B winner and reject a hybrid profile. The test now also reads `settings.store_profile_v5` directly and compares its country, legal name, logo filename, default sale currency, invoice prefix, and branches with the reloaded winner.

- **Test revision:** `9339d8f18546dd4d7ca5991371fd797e9110a728`
- **File SHA-256:** `9f4ce49a28395d90f6a72e9582a24334f0f748c545437fe355c642a51f17bc1a`
- **Direct observer:** serialized settings row read after the independent AppStore reload.
- **Whole-winner checks:** prefix and profile values agree with one captured writer, not a mixed snapshot.

## Scope and remaining dependency

This is stronger direct evidence for durable profile snapshot coherence during overlapping profile writes. It does not drive two SettingsPage dialogs and does not assert a generated invoice number. The latter cannot be added from the current production tree because there is no non-settings `invoicePrefix` consumer; see `SET-008-cross-module-blocker.md`. No central status change is proposed.
