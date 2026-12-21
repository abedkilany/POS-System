# ACC source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. This first accounting batch traced account master/role operations only; other ACC functions continue in later batches.

- **ACC-001 create account:** service validates code/name/type/normal balance, duplicate code and parent, inserts into SQLite, invalidates/account-notifies and writes audit. Invalid-boundary, cross-module, retry, concurrency and failure applicability are REQUIRED; calculation is N/A.
- **ACC-002 edit account:** validates account ID/payload, hierarchy cycle/system-account constraints and duplicate code, then updates persistent account and audit state. Calculation is N/A; other pending mutation axes are REQUIRED.
- **ACC-003 activate/deactivate:** updates shared accounting account status guarded by account/system constraints; calculation N/A; invalid-boundary, cross-module, retry, concurrency and failure applicability REQUIRED. Existing partial reversal evidence remains unchanged.
- **ACC-004 delete account:** deletion route checks account identity and use constraints before changing persistent account state; calculation N/A, with invalid-boundary/cross-module/retry/concurrency/failure REQUIRED.
- **ACC-005 configure account roles:** role assignments are shared accounting configuration consumed by posting paths; invalid-boundary/retry/concurrency/failure applicability REQUIRED, calculation N/A. Sync remains pending until its outbound accounting synchronization boundary is traced.

The 12 ACC unknown cells were individually reviewed against Issue #15 comment 7847797774 and marked `REVIEWED_OPEN`. Bounded accounting service/UI search found no same-ID inverse for account create/edit/delete, role configuration, cash location/opening/payment-account create, period close/create or master-data create. No neighboring operation was treated as exact rollback.
