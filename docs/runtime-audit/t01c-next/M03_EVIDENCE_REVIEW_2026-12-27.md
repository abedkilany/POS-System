# M03 evidence review — 2026-12-27

## Scope and result

Reviewed the requested base `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a` on `audit/t01c/next/arch-m03-r2`. The row-level scope is the 177 open requirements assigned to `tracking_manager=M03`: 123 `PARTIAL`, 44 `MISSING`, and 10 `BLOCKED`. This review did not modify the central ledger (`requirements.csv`, `gaps.csv`, `evidence.json`, or `summary.json`), application code, or tests. It did not run tests, Analyzer, Build, the app, or Actions. Execution remains `NOT_RUN`.

For rows with a recorded witness, I checked the exact `witness_revision:witness_path`, SHA-256, and selector recorded in the row. The result is:

| Evidence check | Rows |
| --- | ---: |
| Exact source exists and recorded SHA-256 and selector match | 74 |
| Selector absent from the exact source | 8 |
| Exact source selector is present, but the ledger has no recorded SHA-256 | 6 |
| Exact revision does not contain the cited path | 8 |
| No witness revision/path recorded | 81 |
| **Total** | **177** |

The nonmatching references are not accepted as independently verified evidence. A matching locator only establishes source identity; it does not resolve the semantic scope or failures recorded by the row. No open status was promoted on locator validity alone.

## Citation integrity exceptions

**Selector absent (8):** `AUX-011.failure_atomicity`, `AUX-051.calculation`, `AUX-075.retry_idempotency`, `AUX-076.failure_atomicity`, `AUX-076.permissions`, `AUX-078.concurrency`, `SYS-022.retry_idempotency`, `SYS-044.failure_atomicity`.

**Missing recorded SHA-256 (6; selector present):** `AUX-025.failure_atomicity`, `AUX-045.permissions`, `AUX-051.cross_module`, `AUX-058.failure_atomicity`, `AUX-069.cross_module`, `SYS-036.retry_idempotency`.

**Exact path unavailable at pinned revision (8):** `SYS-008.failure_atomicity`, `SYS-012.failure_atomicity`, `SYS-019.failure_atomicity`, `SYS-024.failure_atomicity`, `SYS-025.concurrency`, `SYS-026.failure_atomicity`, `SYS-032.physical_reads_writes`, `SYS-040.sync`.

These exceptions require a corrected immutable witness reference or an explicit replacement decision before the cited witness can support static acceptance. `AUX-069` and `AUX-078` are preserved as completed dependencies and were not changed or reimplemented; their open rows listed above were only checked as part of the M03 row-level integrity scan.

## Independent review notes

Three new-worker reviews are recorded under [`worker-reviews/`](worker-reviews/): sync/backup/recovery, settings/configuration, and services/maintenance. The reviews keep status claims scoped to what the indexed operation and observable state support. They call out, among other findings:

- selected restore replaces inventory-derived durable sections without an agreed contract for populated unselected sections (`SYS-002.cross_module` and `.reversal` remain blocked);
- the indexed backup-merge operation has no confirmed Settings entry point (`SYS-003.normal` and `.permissions` remain blocked);
- Direct recovery, snapshot rebuild, factory reset, and local outbox witnesses identify memory/SQLite or imported-data/cursor/ACK split points (`SYS-005`, `SYS-006`, `SYS-007`, and `AUX-082` remain open);
- Settings Direct callers that use the default retired HTTP client do not establish working transport delivery (`AUX-070`, `AUX-075`, and `AUX-077` sync routes remain open);
- database write/audit/refresh are separate awaited steps, and diagnostics handlers require an explicit permission-policy decision (`SYS-012`, `SYS-038`, `SYS-039`, `AUX-040` and `AUX-042` remain open);
- Drive settings are multi-key writes and a remote upload may precede local success-time persistence (`SYS-029`, `SYS-031`, and `SYS-032` remain open).

No application-code change is authorized by this review. An owner decision or a separately authorized code/test correction is needed for the implementation and contract blockers. Existing witness assertions that directly show a split state remain defect evidence, not evidence of atomic success.

## Closeout

The 177 open rows remain open. This review found no safe static promotion that could be made solely from source identity validation; the exact-reference exceptions and known behavioral gaps are documented above and in the focused worker reviews. The next pass should repair or replace the 8 selector mismatches and 6 absent source hashes, plus the 8 unavailable paths, add evidence for the 81 unanchored rows, and address the documented behavior/contract gaps. Maintain the `NOT_RUN` label until the owner authorizes execution. T01c remains open.
