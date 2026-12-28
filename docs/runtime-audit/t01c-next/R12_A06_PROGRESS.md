# R12 A06 progress register

Base: `b5c50cf11066e93183f8785e5acc64b9dfb48516`  
Architect branch: `audit/t01c/next/r12-a06`  
Workers use separate `audit/t01c/next/r12-a06-w1` through `-w3` branches. Candidate evidence remains `NOT_RUN`; no central ledger or projection is edited here.

| Worker | Task | Result | Candidate branch commit |
|---|---|---|---|
| W1 | R12-F1-01 AUX-002.cross_module, AUX-002.retry_idempotency | Accepted: matching downloaded update artifact reused on same-release retry; Settings/SQLite and request-count witness added. | `1ff518bb3ba8b23c9d1525358d25a9a745d40bf8` |
| W1 | R12-F1-02 AUX-032.normal, invalid_boundary, permissions | Accepted: incomplete Windows manifest boundary witness; success route covered by F1-01. Permission policy remains unresolved per prior R4; no policy inferred. | `5edbfbf7b49c514f79a5d773abf38364560c585f` |
| W1 | R12-F1-03 AUX-032.physical_reads_writes, restart | Accepted: Settings-driven download, installer bytes and dual SQLite mirrors verified, then a file-backed store and fresh service reopen the same artifact/record. | `53eee51071be2229d36169229ca68a8302fd160c` |
| W1 | R12-F1-04 AUX-034.cross_module, reversal | Accepted: Settings hands the verified path to an injected launch service; pre-OS failure preserves record/artifact. Actual installed-version rollback is blocked by phase limits and prior R4 evidence. | `a51e46c49e0a9e917b209831f8c137ef76676b64` |
| W1 | R12-F1-05/06 AUX-035 normal, invalid_boundary, permissions, physical_reads_writes, restart | Blocked/skipped: A03-W2 owns the route; external browser download and permission policy cannot be observed/decided in this phase. No owner-file edits. | none |
| W1 | R12-F1-07 AUX-040.reversal | Accepted partial: view-only actor is blocked; manager cleanup removes old ordinary logs while recent, important and audit history remain. Destructive recovery is still blocked by prior R4. | `c4be9f7` |
| W1 | R12-F1-08 AUX-041.reversal | Accepted partial: clear-all requires maintenanceManage and explicit confirmation; cancel preserves app logs, confirmed clear preserves append-only audit history. Deleted technical logs have no restore path. | `654061a` |
| W1 | R12-F1-09 AUX-042.concurrency, failure_atomicity | Accepted partial: concurrent chain verification returns valid and preserves an independent row/hash snapshot; failure_atomicity is N/A/blocked because verification has no write stage or scoped query-failure injector. | `bef1e2a` |
| W1 | R12-F1-10 AUX-056.normal, invalid_boundary, physical_reads_writes, cross_module | Accepted source witness: maps startup gates, service receiver, IO/stub export, manifest decisions, shared status and persisted file/record boundaries. Startup execution remains unrun. | `b5567db` |
| W1 | R12-F1-11 AUX-056.retry_idempotency, concurrency, restart | Accepted source witness: startup single-flight guard and shared status listener map to service; matching installer restore uses record/file checks. Restart readback is supplied by F1-03; no MainShell execution. | `7636d4d` |
| W1 | Worker queue register | Accepted: full W1 task list, witness selectors/hashes, and remaining blockers recorded outside central ledgers. | `6b29ffa` |
| W2 | R12-F2-01 BAR-002.physical_reads_writes, BAR-002.restart | Blocked at route/ownership boundary: task points to barcode scanner; print settings live in A02-W2-owned labels page. Existing witness verifies saved dialog options after AppStore reinitialization only. | none |
| W2 | R12-F2-05 INV-025.retry_idempotency | Accepted: per-warehouse in-flight print guard; overlapped dispatch is suppressed while a later explicit reprint remains possible. | `49c7d76` |
| W2 | R12-F2-04 DLV-004.retry_idempotency | Accepted owner request: A02-W3 already guards overlapping same-note dispatch; request a platform-observer witness for one held dispatch, duplicate tap suppression, and later explicit reprint. No A02 file edited. | request to A02-W3, pending |
| W2 | R12-F2-09 SAL-019.calculation | Accepted: captures actual shared PDF bytes and compares fixture-derived line, subtotal, discount and total text in an English/Helvetica witness. Renderer files remain outside assigned ownership. | `da0ca47` |
| W2 | R12-F2-10 SAL-019.retry_idempotency | Accepted: same-store/sale overlapping share calls coalesce; later click remains a separate share intent. Actual channel dispatch observed. | `52a78f9` |
| W2 | R12-F2-06 PRD-023.retry_idempotency | Blocked/cross-owner request: assigned preview witness checks fields/tiers but not print output; A02-W2 owns print route and A03-W2 owns permission source. Request a platform-observed output/replay witness. | request pending |
| W2 | R12-F2-07 PUR-014.calculation, retry_idempotency | Blocked/cross-owner request: actual Print route is `purchases_page_methods_02.dart` and renderer is `purchase_pdf_service.dart`, neither mapped to an owner; prior witness only builds PDF and checks unchanged rows. | `32da17c` note/request |
| W2 | R12-F2-08 SAL-013.calculation | Accepted owner request: save-print route is A02-W3-owned; existing witnesses are source-only/build-only. Request captured `layoutPdf` bytes with known line/subtotal/discount/total values and saved sale readback. | `eefb6d0` note/request |
| W3 | R12-F3-06 CSH-012.calculation, retry_idempotency, concurrency | Accepted partial: same-receipt concurrent taps coalesce; later explicit reprint dispatches; ledger cardinality/amount unchanged. PDF calculation and unknown-spooler outcome remain unproven. | `fd6ca7f` |
| W3 | R12-F3-07 CUS-007.calculation, retry_idempotency, concurrency | Accepted partial: same-store/account overlapping statement requests coalesce and later explicit print remains available; ledger rows/balance remain unchanged. Numeric PDF values and unknown spooler result remain unproven. | `3409215`, `9e2107d` |
| W3 | R12-F3-08 CUS-008.calculation, retry_idempotency | Blocked at route/ownership boundary: assigned A03-W2 file is only a customer-view getter; actual unpaid-report route/PDF builder are not assigned to W3 and already suppress overlapping clicks. | `3d0ae55` note/request |
| W3 | R12-F3-09 EXP-010.calculation, retry_idempotency | Accepted partial: W3-owned shared helper coalesces overlapping date/account/PDF flows; controlled dispatch witness leaves posted expense unchanged. Numeric PDF values and unknown outcome remain open. | `b373a30` |
| W3 | R12-F3-10 EXP-011.calculation, retry_idempotency | Accepted partial: W3-owned PDF service coalesces overlapping per-expense dispatches; later explicit print remains available, and durable expense state is unchanged. PDF amount and unknown outcome remain open. | `29cd91e`, `28104ed` |
| W3 | R12-F3-11 RPT-017.invalid_boundary | Blocked/N/A by route boundary: ReportsPage accepts no date input and internally builds ordered windows; only picker caller is A01-W1-owned and service boundary is outside W3. | `0afe5b3` note/request |
| W3 | R12-F3-12 SUP-006.calculation | Blocked by output parser boundary: statement PDF uses embedded Tahoma/system TTF and no independent text reader is in dependencies; numeric supplier-statement output remains unclaimed. | `1c7eb54` note |
| W3 | R12-F3-11 RPT-017.invalid_boundary | Blocked/N/A by route boundary: ReportsPage accepts no date input and internally builds ordered windows; only picker caller is A01-W1-owned and service boundary is outside W3. | request to A01-W1 pending |
| W3 | R12-F3-01 AUX-045.permissions | Accepted: empty-grant actor can clear ephemeral draft; SQLite witness confirms no conversation/turn writes. No production change. | `75496aa` |
| W3 | R12-F3-02 AUX-047.retry_idempotency | Accepted: unchanged normalized title returns before store write; repeat-rename UI/SQLite witness added. | `f4e44b2` |
| W3 | R12-F3-03 AUX-050.permissions | Accepted: Excel export requires existing `reports.export` plus current permissions for all report sources; restricted actor sees no action/picker. | `730790c` |
| W3 | R12-F3-04 AUX-051.calculation, cross_module | Blocked for now: no independent PDF text reader/oracle is in the locked package set; custom CMap parsing would be brittle. No source change or export claim. | none |
| W3 | R12-F3-05 CSH-011.calculation | Blocked at route/ownership boundary: actual shift-report route and PDF service are unowned; W3-owned cash_history_panel has no shift-print flow. | none |
| W3 | R12-F3-01–05 local progress note | Accepted as non-central worker register with exact witness hashes and blockers. | `01cff29` |

All accepted worker commits above were pushed to their worker branches. Tests, Analyzer, Build, app, and Actions were not run. No PR was opened and no branch was merged.

## Active queue

- W1: queue exhausted (eligible tasks reviewed or blocked/skipped per dependency/ownership notes).
- W2: queue exhausted (all eligible tasks reviewed or blocked/skipped per dependency/ownership notes).
- W3: queue exhausted (all eligible tasks reviewed or blocked/skipped per ownership/evidence boundaries).
