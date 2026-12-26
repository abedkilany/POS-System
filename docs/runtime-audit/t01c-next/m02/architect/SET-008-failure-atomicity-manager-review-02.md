# SET-008.failure_atomicity — manager review 02 (defect hypothesis; acceptance withdrawn)

- **Central row:** `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal, not an acceptance proposal. This corrects the earlier manager assessment: the test's expected preimage contradicts the inspected owner source order.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Evidence and source conflict

The indexed document-numbering dialog in `lib/features/settings/settings_page_financial_actions.dart:574-666` constructs a new profile and calls `_saveOrganizationProfile`. At `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`, `updateStoreProfile` assigns `_storeProfile` and records an in-memory `store_profile` sync change before awaiting `_saveDirty`.

W3 candidate revision `891ac4bdbd94d4af8e4c49aa6640cc0886707fbe`; `test/runtime_audit_t01c_m02_w3_document_numbering_failure_ui_test.dart`; selector `AUD-T01C-M02-W3-SET-008-FA-02 failed document numbering dialog save preserves profile preimage`; lines `37-145`; SHA-256 `64318a60606136d65ece8ba7ffe20afa63ae0eb3aff41845f32e0d19f0146486`. It drives the exact dialog under a `store_profile_v5` trigger and expects callback error while profile cache, durable profile, sync projections, and queue all remain at preimage. The durable preimage/queue assertions are useful, but static owner ordering predicts that the in-memory profile and sync projection advance before the failed write. No runtime result is claimed, so this candidate cannot be represented as a scoped acceptance witness.

## Scope and next action

Keep as a suspected defect candidate for the document-numbering dialog's failed profile save. A future authorized owner fix/recovery contract should align memory and durable state; then this same UI failure seam can verify the chosen postimage. `SET-008.cross_module` remains separate. No production or central-ledger edits were made.
