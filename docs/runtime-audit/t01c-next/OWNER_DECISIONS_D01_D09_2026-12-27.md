# Owner-approved functional policy — T01c (2026-12-27)

Owner approved the nine recommendations in the project conversation and authorized narrowly scoped application fixes, regression test authorship, and static evidence reconciliation. Source checkpoint: b64582e5e056f157c27c87a2e2afca2ee9850c8b. No tests, Analyzer, Build, app, Actions, or main merge. The 76 keys remain open until their source and witnesses justify acceptance; policy approval is not a status promotion.



### D01: Replay of profile, user, role, brand and BOM/order edits or creates (27 keys)

Use a stable request ID across a retry; distinct intentional creates get new IDs even when values match. Repeated identical edits should not add a duplicate business event; do not add a duplicate business event; an explicitly requested, separately identified audit event may be preserved where existing policy requires it. Preserve authorization and version semantics.

`SET-001.retry_idempotency`, `SET-002.retry_idempotency`, `SET-003.retry_idempotency`, `SET-004.retry_idempotency`, `SET-005.retry_idempotency`, `SET-006.retry_idempotency`, `SET-007.retry_idempotency`, `SET-008.retry_idempotency`, `SET-012.retry_idempotency`, `SET-014.retry_idempotency`, `SET-015.retry_idempotency`, `SET-020.retry_idempotency`, `SET-022.retry_idempotency`, `SEC-001.retry_idempotency`, `SEC-004.retry_idempotency`, `SEC-005.retry_idempotency`, `SEC-007.retry_idempotency`, `SEC-008.retry_idempotency`, `SEC-010.retry_idempotency`, `SEC-011.retry_idempotency`, `SEC-012.retry_idempotency`, `SEC-013.retry_idempotency`, `PRD-007.retry_idempotency`, `MFG-001.retry_idempotency`, `MFG-002.retry_idempotency`, `MFG-005.retry_idempotency`, `MFG-006.retry_idempotency`.

### D02: Stock, manufacturing movement and quotation intent (6 keys)

Same intent cannot double-post quantity, cost, linkage or journal; use operation ID and optimistic version as appropriate. Distinct intentional operations remain valid. Keep audit trail.

`QUO-005.retry_idempotency`, `INV-006.retry_idempotency`, `INV-008.retry_idempotency`, `INV-009.retry_idempotency`, `INV-018.retry_idempotency`, `INV-019.retry_idempotency`.

### D03: Receipt, label, print and export (6 keys)

Do not duplicate dispatch on overlapping clicks or retry a known accepted print request. A failed pre-dispatch request may retry; explicit Reprint is a separate intent. Unknown spooler outcome requires visible uncertainty/retry choice; do not promise physical exactly-once printing.

`BAR-002.retry_idempotency`, `BAR-002.concurrency`, `BAR-002.restart`, `CSH-012.retry_idempotency`, `CSH-012.concurrency`, `INV-025.retry_idempotency`.

### D04: Draft-cart/layout and indexed transient actions (5 keys)

Unposted cart and transfer draft are not posted transactions. Retain unposted invoice/cart drafts across restart without accounting or stock posting; use serialized/versioned saves for layout and reject stale conflicts rather than silently losing edits; preserve held-cart durable contract separately. If transient-only, approve axis applicability through registry governance rather than marking unsupported tests passed.

`SAL-014.concurrency`, `SAL-015.restart`, `INV-031.invalid_boundary`, `INV-031.physical_reads_writes`, `INV-031.reversal`.

### D05: Date boundaries and reports (3 keys)

Reject reversed date ranges with clear validation and no writes; preserve ordered range including applicable cutoff/timezone. Aging as-of report includes original until actual reversal date; reconcile with existing accounting rules.

`ACC-020.invalid_boundary`, `RPT-004.invalid_boundary`, `RPT-017.invalid_boundary`.

### D06: Backup, selected restore, and merge (4 keys)

Selected restore changes only explicitly selected sections plus documented mandatory dependencies; preview those dependencies and preserve all unselected data. Preserve existing supported restore/merge semantics; if indexed Merge lacks an entry point, report the precise UX choice before adding a new action. No unapproved redesign.

`SYS-002.cross_module`, `SYS-002.reversal`, `SYS-003.normal`, `SYS-003.permissions`.

### D07: Device, host, pairing, wipe and upload retries (6 keys)

Same command ID is replay-safe and does not repeat wipe/identity rotation, host transition or upload. Explicit new one-time code/new backup is separate intent. Use provider/peer reconciliation for ambiguous outcomes, not mocked exactly-once promises.

`SYS-007.retry_idempotency`, `SYS-018.retry_idempotency`, `SYS-019.retry_idempotency`, `SYS-022.retry_idempotency`, `SYS-032.retry_idempotency`, `SYS-044.retry_idempotency`.

### D08: Permissions and diagnostics (10 keys)

Use least privilege: viewing cannot trigger mutation, export protected data without permission, reveal pairing secrets, or clean logs. Keep important/audit logs by default; preserve existing diagnostic trace scope unless an explicit persistent trace contract is required by the index; destructive cleanup must be explicitly authorized; classify nonreversible operations with documented recovery.

`SEC-014.permissions`, `SYS-043.physical_reads_writes`, `SYS-043.failure_atomicity`, `SYS-043.restart`, `AUX-040.reversal`, `AUX-041.reversal`, `AUX-045.permissions`, `AUX-050.permissions`, `AUX-076.permissions`, `AUX-077.permissions`.

### D09: Migrations, recovery, secure storage and startup synchronization (9 keys)

Prefer forward recovery or verified pre-migration backup restore for irreversible schema/cost migration; never restore secrets to plaintext JSON. Replicate company-owned business changes where existing authorized synchronization requires it; keep device-only metadata and secrets local; require receiver/readback for real sync obligations.

`AUX-015.reversal`, `AUX-015.sync`, `AUX-061.sync`, `AUX-063.reversal`, `AUX-063.sync`, `AUX-064.sync`, `AUX-072.reversal`, `AUX-073.reversal`, `AUX-080.reversal`.



## Implementation boundaries
- Preserve intentional new operations, audit history, accounting and stock invariants, permission checks and existing design. Do not widen retired transports or expose secrets.
- Unresolved implementation specifics (e.g. distinct Merge UI, trace applicability, schema migration reversal) must not be silently invented. Use existing source-backed contract where clear; escalate conflicts. No unchecked N/A status.
- Allowed: narrow code repair, test source and immutable witness reconciliation. No executed PASS claims, no production access, no changes to main.
