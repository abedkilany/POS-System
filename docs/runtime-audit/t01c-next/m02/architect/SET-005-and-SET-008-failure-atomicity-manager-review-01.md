# SET-005 and SET-008 failure atomicity — manager review 01 (open)

- **Central rows:** both remain `PARTIAL / UNRESOLVED / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger unchanged.

## SET-005.failure_atomicity — branding save

W3's current UI candidate revision `b1d2589468b9e3538babfb0cff6a58e62efce7ac`, `test/runtime_audit_t01c_m02_w3_branding_failure_ui_test.dart`, selector `AUD-T01C-M02-W3-SET-005-FA-02 failed branding dialog save preserves profile preimage`, lines `37-143`, SHA-256 `f20877ea7855544ccba71008efa3f975a0336f6cf77089ae7ae16f0713f04f43`, opens the actual branding dialog, changes the footer, and saves while `store_profile_v5` is trigger-rejected. It asserts callback error; in-memory/durable profile preimage; and unchanged matching `pending_sync_changes`, `sync_events`, joined `sync_queue`, and in-memory profile sync projection.

The consumer evidence is now complete, but central `required_evidence` still points to `settings_page_financial_actions.dart:22-574`, while the actual branding consumer is `settings_page_organization_actions.dart:286-464`. This needs central owner/architect clarification before acceptance. Candidate and dependency are documented in W3 metadata commit `2a3a3a99`.

## SET-008.failure_atomicity — document numbering save

Manager review 02 (`556d29df`) has submitted W3's actual document-numbering dialog witness as an eligible scoped acceptance proposal. Exact test revision `891ac4bdbd94d4af8e4c49aa6640cc0886707fbe`, selector `AUD-T01C-M02-W3-SET-008-FA-02`, lines `37-145`, SHA-256 `64318a60606136d65ece8ba7ffe20afa63ae0eb3aff41845f32e0d19f0146486` exercises the dialog and checks callback error, profile preimage, pending changes, events, joined durable queue, and sync projection. It covers only dialog save failure. `SET-008.cross_module` remains separately open; production search found no non-settings invoice-prefix consumer, so owner-confirmed intended consumer/contract is the next dependency.
