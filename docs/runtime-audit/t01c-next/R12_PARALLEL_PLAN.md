# R12 — six architects / 18 workers (proposed execution manifest)

Immutable application baseline: `bc23d648398d3beffbe5c7e26995bf4bce179ea2` (R11 batch 15, 3066/3428 ACCEPTED_NOT_RUN; 362 open). This plan only; no source, ledger, execution or PR changes. No worker has been launched. Plan covers all 362 distinct open requirements, 176 functions, grouped to **200 executable tasks** (one operation or separable acceptance boundary per task), not 200 claimed fixes. The 9 environment holds and 29 blocked requirements are included, not extra. Counts are task sizing, not time estimates. Six sessions, exactly three managed workers per session; one task at a time per worker, with sequential dependencies on split tasks.

## Ownership and task totals

| Architect | Scope | Tasks | Requirements | W1 | W2 | W3 |
|---|---|---:|---:|---:|---:|---:|
| A01 | Accounting, cash and expense mutations | 33 | 39 | 13 | 10 | 10 |
| A02 | Sales, purchases, products, inventory and manufacturing | 37 | 47 | 15 | 12 | 10 |
| A03 | Identity, accounts, permissions and profile settings | 35 | 79 | 12 | 13 | 10 |
| A04 | Synchronization, pairing, device lifecycle and Direct/LAN | 30 | 78 | 10 | 10 | 10 |
| A05 | Backup, restore, startup, migrations and local database | 32 | 61 | 11 | 10 | 11 |
| A06 | Print/export, updater, diagnostics and assistant | 33 | 58 | 11 | 10 | 12 |
| **Total** | | **200** | **362** | | | |

## Files

- [R12_TASKS.csv](R12_TASKS.csv): one row per task, exact axes, dependency, source route and cross-file owner.
- [R12_REQUIREMENT_ASSIGNMENTS.csv](R12_REQUIREMENT_ASSIGNMENTS.csv): exact requirement-level trace, R11 classification and prior witness, pinned R4 review/central repair references where applicable.
- [R12_FILE_OWNERS.csv](R12_FILE_OWNERS.csv): exclusive writer for indexed source paths and inspected shared services. Registry paths are route anchors, not an exhaustive write whitelist. Before editing any additional source/test file, register its path with the architect and central; no concurrent writers. Existing test files may have multiple candidate readers, but a single writer. New tests use unique R12-Axx-Wx names. Central alone regenerates shared file indices after integrated batches.

## Dispatch procedure (after owner's execution authorization)

1. Each architect opens a distinct branch `audit/t01c/next/r12-a01` … `r12-a06` from this published planning commit; create independent worktrees/branches `.../r12-aXX-w1` through `w3`. Verify actual remote head and configured model (owner's usual Luna 6 High if available; disclose fallback). Start exactly three workers and verify they are running. No old workers are resumed.
2. Assign each worker only its first eligible task from R12_TASKS.csv. Architect reviews each delivery against **all exact requirement IDs** and current source, then returns insufficient work to same worker for correction, or accepts it as a candidate and dispatches next eligible task automatically. Maintain three active workers as long as eligible tasks remain. Do not stop at one blocker or after a report. Dependency means previous task accepted by architect; if blocked, skip to independent task. Never fake a runtime pass.
3. Reuse prior R4 & central candidate changes selectively; do not repeat inventory or wholesale cherry-pick earlier branches. Existing code defects: fix application source and author precise regression in the owned boundary; check confirmed owner policy D01–D09, do not infer new product decisions or revive retired Direct transport. For test-only/evidence review: use exact indexed entry + actual assertions, file/revision/selector/hash; strengthen missing assertions where needed. Environment tasks: implement safe deterministic seams/fixtures where possible, isolate external/live-only witness; never use production data or live destructive routes. Keep genuine blockers open with exact reason and continue.
4. Shared file rule: designated writer owns entire file across all architects; requesting worker supplies exact method/desired patch + regression, owner incorporates it in their branch and returns commit/merge dependency. No parallel edits to same shared path. Architect resolves within group; cross-group owner communicates via central integration, not the owner's repeated prompting. Shared helper edits require precise scope, rebase dependent branches, revalidate affected accepted axes only if evidence invalidated. Do not let cross-team messages halt unrelated tasks. AppStore parts are separate files, not permission to edit all of AppStore.
5. Commit source and tests in scoped commits with `[skip ci]`, push progress after each accepted task or small related batch. Record requirement IDs, source/test paths, exact selector and SHA-256, changes and dependency in a minimal per-team progress register; no repetitive reports. Architect reviews candidate static evidence; central is the only writer to requirements.csv / summary.json / gaps.csv / evidence.json. No tests, Analyzer, Build, app, Actions, PR or main merge at this phase. All evidence NOT_RUN.
6. Stop only when no eligible tasks remain, user orders stop or actual platform capacity limit. Leave exact last/next task ID and branch SHA. Do not inflate status for tests not run. Central integrates reviewed candidates, recomputes ledger/projections, resolves documented contract/environment holds; no mass acceptance based on file presence.

## Cross-team file boundaries (source reviewed at the pinned baseline)

- A01: accounting service ledger/cheque mutations and expense catalog. A04 handles shared sync implementation for A01 ACC-011/015/021/022; unresolved OD-021 vs R10 policy conflict must be settled explicitly before expanding accounting data payloads. A01 owns business meaning/fixtures; A04 owns transport patch.
- A02: `app_store_sales_returns.dart` DLV-003 repeated delete currently has missing-ID guard only, mutates memory/outbox before _saveDirty; repair durable stable ID and rollback together. QUO-002 sale/link and PUR-005 concurrent receipt need transaction boundary. A02-W1 owns `app_store_warehouse_cash_transfers_refunds.dart`, including changes requested by W3 PUR-012; validate replay before entitlement exhaustion and concurrent entitlement in the relevant voucher path. Do not reimplement accepted sequential PUR-005 and INV-019 witnesses from batch 15.
- A03: `updateStoreProfile` in `app_store_persistence_sync_core_maintenance.dart` mutates cache/AccountingService, records event before _saveDirty; selectively review published profile atomicity fix, extend exact fields. A03-W1 is the file writer; A05-W3 requests cleanup/reset changes in that file (AUX-004/SYS-008). A03-W2 owns identity/credentials files; A04-W2 requests host transfer/pairing method changes there. SEC-014 requires actual LoginGate peer-response route, not just local SQLite mirror evidence.
- A04: auto LAN/Direct controllers, sync orchestration, monitoring and pairing; A04-W1 owns shared outbox helper. A05 requests changes to Phase8 accounting recovery and mutation in same outbox file, A01 and A02 request needed business transaction helper changes. A04 handles transport-side prerequisites for A05 AUX-070 and A03 SEC-014; do not add a live Direct client to retired paths without a specific compatible contract.
- A05: startup and typed SQLite, backup/restore/admin writes; `app_split_01.dart`, backup import/merge; AUX-004 cannot be proven by legacy mirror when typed table remains soft-deleted. Preserve reference/history-safe purge semantics and rollback before publishing memory. SRC SYS-028/029/031 candidate and ZIP/file metadata boundary; avoid real Drive/account changes. A05-W1 owns startup/shared database files; A02/A03/A04 request migrations or storage changes. Shared settings backup UI stays owned by A05 per file map.
- A06: print/PDF calculation and repeated side effects, updater and diagnostics. Source `app_update_service_io.dart` includes check/download/record/launch; retain prior installer on failed new attempt; no actual install. For print invocation in expenses, purchases, products, delivery notes or sales shared files, owners A01/A02 integrate the exact UI method patch; A06 owns output services and dedicated witnesses. Do not claim physical printer or OS share success from mock output.

## Historical closure boundary (not added to 362)

298 historical cells remain `RESOLVED_PARTIAL` under approved owner policy (23 with additional static support, 275 preserved partial; 0 approved closed). 65 open historical planning requirement links are already counted in the 362. Linked cells appear on task rows as review context, not additional mandatory acceptance. After all applicable current witnesses are integrated, centrally reconcile historical.json with exact new evidence and preserve owner partial decisions where still applicable; no blanket reopening or blanket closure. This historical final reconciliation and actual test execution are separate gates, not claimed completed by this plan.

## Immutable prior reviews

- [R11 batch 14/15 findings](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/runtime-audit/t01c-next/R11_CENTRAL_REVIEW.md) and [routing](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/runtime-audit/t01c-next/R11_REMEDIATION_ROUTING_2026-12-27.csv).
- [Central repair candidates](https://github.com/abedkilany/POS-System/blob/3cb078ed8b81149309879aac6e4d0d94fe3a7ffd/docs/runtime-audit/t01c-next/CENTRAL_DEFECT_REMEDIATION_R1.csv), [central R10 review](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/runtime-audit/t01c-next/R10_CENTRAL_REPAIR_REVIEW.csv).
- [M01 R4](https://github.com/abedkilany/POS-System/blob/d7f82d282095a7ad78d7bcdf83b80ca978c3f995/docs/runtime-audit/t01c-next/M01_R4_CHECKPOINT.md).
- [M02 R4](https://github.com/abedkilany/POS-System/blob/5b56b1350e8f958f1c1e04b7682068db3f785366/docs/runtime-audit/t01c-next/M02_R4_CHECKPOINT.md).
- [M03 R4](https://github.com/abedkilany/POS-System/blob/e05a739969b6aa30c142c1136f1ec9e58a875b57/docs/runtime-audit/t01c-next/M03_R4_EXECUTION.md).
- [Function registry](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/runtime-audit/registry.json), [owner decisions](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/runtime-audit/OWNER_DECISIONS.md) and [source index](https://github.com/abedkilany/POS-System/blob/bc23d648398d3beffbe5c7e26995bf4bce179ea2/docs/FILE_INDEX.md).

## Per-worker queues

### A01 — Accounting, cash and expense mutations
- **W1 Ledger/master data, cheques and sync** — 13 tasks / 15 requirements. Queue: R12-A1-01 ACC-002; R12-A1-02 ACC-008; R12-A1-03 ACC-010; R12-A1-04 ACC-011; R12-A1-05 ACC-012; R12-A1-06 ACC-012 (follow-up); R12-A1-07 ACC-013; R12-A1-08 ACC-013 (follow-up); R12-A1-09 ACC-014; R12-A1-10 ACC-015; R12-A1-11 ACC-016; R12-A1-12 ACC-021; R12-A1-13 ACC-022.
- **W2 Assets, cash, expense draft/refund and supplier/report** — 10 tasks / 12 requirements. Queue: R12-A2-01 ACC-017; R12-A2-02 ACC-018; R12-A2-03 ACC-019; R12-A2-04 CSH-001; R12-A2-05 CSH-002; R12-A2-06 EXP-001; R12-A2-07 EXP-001 (follow-up); R12-A2-08 EXP-009; R12-A2-09 RPT-004; R12-A2-10 SUP-002.
- **W3 Expense categories/types** — 10 tasks / 12 requirements. Queue: R12-A3-01 EXP-012; R12-A3-02 EXP-012 (follow-up); R12-A3-03 EXP-013; R12-A3-04 EXP-014; R12-A3-05 EXP-015; R12-A3-06 EXP-015 (follow-up); R12-A3-07 EXP-016; R12-A3-08 EXP-017; R12-A3-09 EXP-018; R12-A3-10 EXP-018 (follow-up).

### A02 — Sales, purchases, products, inventory and manufacturing
- **W1 Inventory/manufacturing** — 15 tasks / 19 requirements. Queue: R12-B1-01 AUX-015; R12-B1-02 INV-002; R12-B1-03 INV-003; R12-B1-04 INV-006; R12-B1-05 INV-007; R12-B1-06 INV-008; R12-B1-07 INV-009; R12-B1-08 INV-011; R12-B1-09 INV-018; R12-B1-10 INV-019; R12-B1-11 INV-031; R12-B1-12 MFG-001; R12-B1-13 MFG-002; R12-B1-14 MFG-005; R12-B1-15 MFG-006.
- **W2 Products/barcodes/quick grid** — 12 tasks / 15 requirements. Queue: R12-B2-01 BAR-003; R12-B2-02 BAR-004; R12-B2-03 PRD-001; R12-B2-04 PRD-007; R12-B2-05 PRD-012; R12-B2-06 PRD-015; R12-B2-07 PRD-016; R12-B2-08 PRD-017; R12-B2-09 PRD-020; R12-B2-10 PRD-021; R12-B2-11 PRD-024; R12-B2-12 SAL-014.
- **W3 Sale/purchase/quotation/delivery** — 10 tasks / 13 requirements. Queue: R12-B3-01 AUX-068; R12-B3-02 DLV-003; R12-B3-03 PUR-001; R12-B3-04 PUR-004; R12-B3-05 PUR-005; R12-B3-06 PUR-012; R12-B3-07 QUO-002; R12-B3-08 QUO-005; R12-B3-09 SAL-004; R12-B3-10 SAL-015.

### A03 — Identity, accounts, permissions and profile settings
- **W1 Store profile and financial configuration** — 12 tasks / 33 requirements. Queue: R12-C1-01 SET-002; R12-C1-02 SET-003; R12-C1-03 SET-004; R12-C1-04 SET-005; R12-C1-05 SET-006; R12-C1-06 SET-007; R12-C1-07 SET-008; R12-C1-08 SET-012; R12-C1-09 SET-014; R12-C1-10 SET-015; R12-C1-11 SET-020; R12-C1-12 SET-022.
- **W2 Identity/users/roles/bootstrap** — 13 tasks / 19 requirements. Queue: R12-C2-01 SEC-001; R12-C2-02 SEC-003; R12-C2-03 SEC-004; R12-C2-04 SEC-005; R12-C2-05 SEC-006; R12-C2-06 SEC-007; R12-C2-07 SEC-008; R12-C2-08 SEC-009; R12-C2-09 SEC-010; R12-C2-10 SEC-011; R12-C2-11 SEC-013; R12-C2-12 SET-001; R12-C2-13 SET-009.
- **W3 Admin, secrets, resume and online credentials** — 10 tasks / 27 requirements. Queue: R12-C3-01 AUX-021; R12-C3-02 AUX-021 (follow-up); R12-C3-03 AUX-022; R12-C3-04 AUX-023; R12-C3-05 AUX-061; R12-C3-06 AUX-080; R12-C3-07 SEC-012; R12-C3-08 SEC-014; R12-C3-09 SEC-014 (follow-up); R12-C3-10 SEC-014 (follow-up).

### A04 — Synchronization, pairing, device lifecycle and Direct/LAN
- **W1 Auto sync, transport and revocation** — 10 tasks / 23 requirements. Queue: R12-D1-01 AUX-011; R12-D1-02 AUX-024; R12-D1-03 AUX-025; R12-D1-04 AUX-025 (follow-up); R12-D1-05 AUX-067; R12-D1-06 SYS-015; R12-D1-07 SYS-017; R12-D1-08 SYS-023; R12-D1-09 SYS-040; R12-D1-10 SYS-044.
- **W2 Pairing/recovery and host transfer** — 10 tasks / 29 requirements. Queue: R12-D2-01 AUX-069; R12-D2-02 AUX-078; R12-D2-03 SYS-005; R12-D2-04 SYS-006; R12-D2-05 SYS-013; R12-D2-06 SYS-014; R12-D2-07 SYS-018; R12-D2-08 SYS-019; R12-D2-09 SYS-020; R12-D2-10 SYS-022.
- **W3 Device monitoring, registry and traces** — 10 tasks / 26 requirements. Queue: R12-D3-01 AUX-030; R12-D3-02 AUX-075; R12-D3-03 AUX-075 (follow-up); R12-D3-04 AUX-076; R12-D3-05 AUX-077; R12-D3-06 AUX-077 (follow-up); R12-D3-07 SYS-024; R12-D3-08 SYS-025; R12-D3-09 SYS-026; R12-D3-10 SYS-043.

### A05 — Backup, restore, startup, migrations and local database
- **W1 Startup, SQLite foundation and accounting replay** — 11 tasks / 18 requirements. Queue: R12-E1-01 AUX-010; R12-E1-02 AUX-010 (follow-up); R12-E1-03 AUX-029; R12-E1-04 AUX-058; R12-E1-05 AUX-060; R12-E1-06 AUX-063; R12-E1-07 AUX-063 (follow-up); R12-E1-08 AUX-064; R12-E1-09 AUX-072; R12-E1-10 AUX-073; R12-E1-11 AUX-074.
- **W2 Local/Drive backup and due checks** — 10 tasks / 18 requirements. Queue: R12-E2-01 AUX-012; R12-E2-02 AUX-013; R12-E2-03 AUX-026; R12-E2-04 AUX-027; R12-E2-05 AUX-027 (follow-up); R12-E2-06 SYS-028; R12-E2-07 SYS-029; R12-E2-08 SYS-031; R12-E2-09 SYS-032; R12-E2-10 SYS-032 (follow-up).
- **W3 Restore, reset, cleanup and database admin** — 11 tasks / 25 requirements. Queue: R12-E3-01 AUX-004; R12-E3-02 AUX-004 (follow-up); R12-E3-03 AUX-070; R12-E3-04 AUX-070 (follow-up); R12-E3-05 SYS-002; R12-E3-06 SYS-003; R12-E3-07 SYS-007; R12-E3-08 SYS-008; R12-E3-09 SYS-012; R12-E3-10 SYS-036; R12-E3-11 SYS-039.

### A06 — Print/export, updater, diagnostics and assistant
- **W1 Updater, diagnostics/logs** — 11 tasks / 25 requirements. Queue: R12-F1-01 AUX-002; R12-F1-02 AUX-032; R12-F1-03 AUX-032 (follow-up); R12-F1-04 AUX-034; R12-F1-05 AUX-035; R12-F1-06 AUX-035 (follow-up); R12-F1-07 AUX-040; R12-F1-08 AUX-041; R12-F1-09 AUX-042; R12-F1-10 AUX-056; R12-F1-11 AUX-056 (follow-up).
- **W2 Operational printing and document output** — 10 tasks / 13 requirements. Queue: R12-F2-01 BAR-002; R12-F2-02 BAR-002 (follow-up); R12-F2-03 BAR-002 (follow-up); R12-F2-04 DLV-004; R12-F2-05 INV-025; R12-F2-06 PRD-023; R12-F2-07 PUR-014; R12-F2-08 SAL-013; R12-F2-09 SAL-019; R12-F2-10 SAL-019 (follow-up).
- **W3 Assistant, statements, accounting/cash reports** — 12 tasks / 20 requirements. Queue: R12-F3-01 AUX-045; R12-F3-02 AUX-047; R12-F3-03 AUX-050; R12-F3-04 AUX-051; R12-F3-05 CSH-011; R12-F3-06 CSH-012; R12-F3-07 CUS-007; R12-F3-08 CUS-008; R12-F3-09 EXP-010; R12-F3-10 EXP-011; R12-F3-11 RPT-017; R12-F3-12 SUP-006.
