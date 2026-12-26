# SET-008.failure_atomicity — manager acceptance review 01

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at baseline `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`.
- **Manager disposition:** eligible to submit as `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`, limited to a failed document-numbering store-profile save.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. This review reuses existing evidence; it does not add a duplicate test or change the central ledger.

## Evidence verified

- The indexed setting is `SET-008.failure_atomicity` / “Configure document numbering.” At production revision `02b8cef554d2caf26b485b6813e366963d97ee49`, the settings flow persists the new document-numbering profile via `updateStoreProfile`; the persistence owner is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`.
- Existing isolated witness is in `test/runtime_audit_w14_store_currency_test.dart`, selector `AUD-T01C-W14-SET-008-FA-01` (combined selector also lists adjacent SET failure-atomicity keys), lines `1083-1145`; Git blob `d367646a3ec5fd93a0d1dfc8eb2ccda64f269d92`; full-file SHA-256 `d03dc8727b311f17978f768b8fa0b62257859de73942b7b71a7d5b59966ffd8c`.
- A temporary trigger aborts the `store_profile_v5` settings insert during the owner update. The witness compares the in-memory document-numbering prefix and complete profile fields to the captured preimage, verifies the serialized durable profile is unchanged, checks there is no in-memory `store_profile` sync change, and reloads the profile to confirm the prior name remains.

## Scope

This directly witnesses the document-numbering profile save failure and its selected durable/cache/sync invariants. It does not establish invoice issuance/number allocation or concurrent profile updates. The evidence is static and the test remains unexecuted.
