# T01c R17 — final source remediation campaign

Base source/ledger: `07e1dae542c2f8c89a06762afb30a0009eb2454a`. Seven architects, each with three actual workers, 288 unique open keys. Baseline: 3139 ACCEPTED_NOT_RUN, 177 PARTIAL, 111 MISSING, 1 owner-approved non-applicable, 0 BLOCKED; execution NOT_RUN. The campaign is open; no completion is presumed.

| Architect | Scope | Keys | W1/W2/W3 |
|---|---|---:|---|
| A01 | Accounting, expenses, cash and party ledger | 42 | 14/14/14 |
| A02 | Products, purchasing, barcode, stock and manufacturing | 40 | 14/13/13 |
| A03 | Security, identity, financial and organizational settings | 43 | 15/14/14 |
| A04 | Synchronization configuration, pairing, orchestration and Direct transport | 40 | 14/13/13 |
| A05 | Backup, recovery, data actions and sync settings | 41 | 14/14/13 |
| A06 | Sync monitoring, startup migration, storage and maintenance | 40 | 14/13/13 |
| A07 | Sales, quotations, delivery, admin, suppliers, application shell and assistant | 42 | 14/14/14 |

## Required orchestration
- Each architect creates its own branch `audit/t01c/next/r17-a0N` from the *plan commit* on the central integration branch, containing these manifests. The plan commit is a direct child of the base cited above. Start with three real workers; use Luna 6 High if available and report actual settings, never fabricate model/worker use. Assign exactly one key at a time per worker, within its 13–15 key queue. Review every delivery before giving that worker its next key, return inadequate work for correction, and use parallelism across independent files. If lane capacity or dependency requires redistribution, document it without duplicate keys.
- Read current implementation, prior candidate and review links, R16 owner decisions and prior owner decisions. Reuse valid evidence; implement real defect repairs and targeted tests as needed. No re-auditing accepted keys unless an actual regression is discovered. Do not infer acceptance from a report, an unexecuted test alone, filename, or selector.
- Resolve unambiguous source/contract decisions within existing behavior; never invent financial rules, permissions, data-loss or security semantics. Escalate only actual unresolved owner decisions in a precise written record; continue all other work without waiting. For environment-dependent keys author deterministic fixtures when possible; do not label runtime-only checks passed.
- Application edits permitted within scoped functions; preserve behavior outside the requested remediation. Use per-file locks within each architect. See R17_SHARED_FILE_OWNERSHIP.csv for indexed overlap; primary editor owns shared-file implementation; other architects submit exact patch request and witness separately. Before any edits to additional shared dependencies, record ownership/patch plan in the architect report; do not merge another active branch. Keep changes modular, avoid unrelated formatting, destructive operations, and scope growth. Central handles conflicts and any cross-architect patch requests; this manifest is not an exhaustive dependency map.
- Per task record requirement ID, before and proposed status, source changes, exact test path, unique selector, line, source SHA-256, commit, why the witness matches the requested axis and the code behavior, and any actual remaining gap. Distinguish SOURCE_READY / PARTIAL / BLOCKED / OWNER_DECISION / ENVIRONMENT. No passing claims, no central ledger modifications by architects. Every test stays NOT_RUN. Existing owner-approved N/A must not be counted as acceptance.
- Push each reviewed batch using `[skip ci]`, no PR/main/force push, no Tests/Analyzer/Build/application/Actions. Maintain `docs/runtime-audit/t01c-next/r17/A0N_PROGRESS.csv` and `A0N_HANDOVER.md` on own branch, list all assigned IDs without silently dropping any, report exact branch head, actual workers and settings and remaining blockers. Do not stop after producing a review/report; continue assigning and correcting until all queues exhausted or actual hard blocker/resource limit. In that event preserve all completed work and exact resume point.
- Central reviewer alone integrates branches, adjudicates every proposed disposition against the exact indexed axis, reconciles all ledger artifacts, checks source anchors and does not mark executed success. Final execution gate requires separate authorization.

Files: R17_ASSIGNMENTS.csv, per-architect assignment CSVs, R17_SHARED_FILE_OWNERSHIP.csv. All 288 keys appear exactly once; grouping keeps all axes of each function with one architect and worker. Prior routing references are retained.
