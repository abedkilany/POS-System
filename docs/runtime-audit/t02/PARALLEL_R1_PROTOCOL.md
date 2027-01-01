# T02 parallel review — round 1 | 2027-01-01

## Immutable scope and authority

- Repository: abedkilany/POS-System (Ventio Old).
- Preparation base derives solely from benchmark A01 head `56ce42c2d725937edda7d931cc637429cbd77d85`; its production/tests tree is identical to central Wave 08 `de87fba72647f992a3d5972acda36565c4069d98`. The benchmark's 661 classifications remain **candidate** evidence, not centrally accepted or runtime-tested.
- The central branch `audit/t02/review-wave01` and Main are untouched; no architect may merge, update central registers, or use another architect's branch.
- The exact worklist is `docs/runtime-audit/t02/PARALLEL_R1_ASSIGNMENTS.csv`. It contains every one of the 2,746 PENDING rows in the benchmark register, each exactly once and assigned to one owner; all remaining cases of a function ID go to one owner. The 661 benchmark-reviewed cases, the prior 18 reviewed/scope-pending rows, two owner N/A and AUX-034.reversal (BLOCKED_WINDOWS) are excluded. The preparation does not alter any status.

| Owner | Cases | Function groups | Estimated effort units | Branch |
|---|---:|---:|---:|---|
| A01 | 462 | 53 | 2346 | `audit/t02/parallel-r1-a01` |
| A02 | 454 | 47 | 2314 | `audit/t02/parallel-r1-a02` |
| A03 | 460 | 50 | 2337 | `audit/t02/parallel-r1-a03` |
| A04 | 459 | 51 | 2325 | `audit/t02/parallel-r1-a04` |
| A05 | 454 | 50 | 2306 | `audit/t02/parallel-r1-a05` |
| A06 | 457 | 56 | 2282 | `audit/t02/parallel-r1-a06` |
| Total | 2746 | 307 | 13910 | |

Effort units are a planning heuristic only: 4 ordinary/boundary/permissions, 5 physical reads/cross-module/restart, 6 sync/retry/concurrency/failure/calculation/reversal. Actual complexity varies. Grouping preserves function IDs and mostly aligns business families; AUX is shared by complete function groups. Sharing read-only source files is permitted.

## Orders for each architect (A01–A06)

1. Work alone, no workers or subagents. Model preferred Luna 6 High. Target 60 minutes, hard timebox 90 minutes of review and documentation; if the assigned cases are done earlier, deliver early. No arbitrary case quota beyond your exact assigned list. If time expires, preserve findings and report unreviewed IDs explicitly.
2. Verify branch and preparation commit before editing. Read T02 HANDOVER.md, this protocol, the benchmark report/evidence for judgment examples, and the REVIEW_REGISTER.csv as snapshot (do not edit). Note: HANDOVER/CHECKPOINT predate the benchmark/round; this protocol and the assignment CSV supersede their execution order for this round only.
3. Filter assignment CSV by your exact owner. Review actual source/call paths, current schema, fixture isolation, imports/APIs, exact assertions and expected values, happy/failure/retry/side-effect semantics for that requirement. Use the exact T01 evidence locator in `docs/runtime-audit/t01c-next/requirements.csv` and wave 03/04 route updates where applicable; historical variant paths are not equivalent by name alone. Reuse source reads across a function but record case-specific findings. Prefer high-risk paths first within your owned scope; do not repeat benchmark results.
4. Classifications: `REVIEWED_VALID_NOT_RUN` only for adequately supported static technical review; `REVIEWED_DEFECT_NOT_RUN` when concrete defect is present in production or witness (identify which); `REVIEWED_INCONCLUSIVE_NOT_RUN` when material evidence is inadequate or scope unresolved. If not reviewed at all, leave it PENDING. Never pronounce runtime PASS.
5. **No repairs.** No edits to application, test files, workflow config, T01 ledger, benchmark evidence, handover, assignment or shared REVIEW_REGISTER.csv. The ONLY new/edited files allowed are:
   - `docs/runtime-audit/t02/PARALLEL_R1_<OWNER>_EVIDENCE.csv`
   - `docs/runtime-audit/t02/PARALLEL_R1_<OWNER>_REPORT.md`
   In both paths replace literal <OWNER> with your uppercase owner code. Keep CSV exactly one row per reviewed assigned requirement. Header:
   `requirement_id,t02_semantic_status,production_source,witness,review_evidence_and_scope,defect_ids,defect_location,execution`
   Use exact path and line ranges and case-specific explanation. Namespace defect IDs `R1-<OWNER>-D001` etc.; reuse ID for same root defect within your batch. Include precise effect and defect type in evidence. No empty or generic justification; do not count locator-only inspection.
6. **Strict restrictions:** no Tests/Analyzer/Build/app/Actions, no Dart/Flutter/Node tests, no Linux runtime validation, no Main merge, no workflow modifications. All rows NOT_RUN. All commits include `[skip ci]`. No branch force-push. Push incremental evidence checkpoints approximately every 100 reviewed rows or 15 minutes, and verify remote head. Static CSV reconciliation only.
7. Deliver final report: exact assigned/reviewed/unreviewed counts; valid/defect/inconclusive counts, unique defect IDs, their affected requirements; actual elapsed time and throughput; base/branch/final SHA, no execution, and all unresolved limits. Confirm zero out-of-scope rows, duplicate IDs and non-owned edits. Only central reviewer reconciles all six evidence files, deduplicates cross-architect defects, samples technical dispositions, and records any candidate acceptance; this round alone cannot close T02 or T03.

The 90-minute ceiling is a planning decision, not permission to bypass quality or to perform remediation. If all 2,746 are reviewed, separate repair and unresolved-review queues remain, including the original benchmark defects and Windows gate.
