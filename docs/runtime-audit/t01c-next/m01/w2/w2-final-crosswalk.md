# M01-W2 final open-key crosswalk

Source ledger: `/workspace/POS-System/docs/runtime-audit/t01c-next/requirements.csv` at architect branch HEAD `7f8d0d4a`. Ownership source: `/workspace/POS-System-w2/docs/runtime-audit/t01c-evidence-repair/M01_assignment.json`. Worker manifest: `/workspace/POS-System-w2/docs/runtime-audit/t01c-next/m01/w2/candidates.json`.

Open W2 keys: **188**; `MISSING`: **47**; `PARTIAL`: **141**. All ledger execution fields are `NOT_RUN`.

Worker delivery/evidence files scanned: `delivery-productivity-03.json`, `evidence.json`. Neither file contains a currently open W2 key. The accumulated candidate manifest is cross-referenced per key; all eight open keys with a worker candidate have a matching test file in this checkout.

## Review state

| Crosswalk state | Keys |
|---|---:|
| no exact witness linked | 125 |
| linked witness exists; semantic review remains open | 55 |
| candidate awaits architect disposition | 8 |

## Open keys by function

| Function | Open keys |
|---|---:|
| CUS-007 | 8 |
| SAL-003 | 8 |
| PUR-014 | 8 |
| EXP-007 | 8 |
| SAL-016 | 7 |
| CSH-003 | 7 |
| SAL-013 | 6 |
| SAL-020 | 6 |
| PUR-004 | 6 |
| PUR-010 | 6 |
| EXP-014 | 6 |
| CSH-011 | 6 |
| ACC-016 | 6 |
| CUS-006 | 5 |
| QUO-005 | 5 |
| PUR-017 | 5 |
| EXP-008 | 5 |
| EXP-017 | 5 |
| ACC-007 | 5 |
| RPT-019 | 5 |
| AUX-074 | 5 |
| AUX-083 | 5 |
| PUR-007 | 4 |
| CSH-008 | 4 |
| ACC-005 | 4 |
| AUX-030 | 4 |
| SUP-003 | 3 |
| SAL-005 | 3 |
| SAL-007 | 3 |
| QUO-006 | 3 |
| EXP-009 | 3 |
| ACC-019 | 3 |
| RPT-002 | 3 |
| RPT-015 | 3 |
| ACC-002 | 2 |
| ACC-008 | 2 |
| ACC-014 | 2 |
| ACC-021 | 2 |
| RPT-003 | 2 |
| RPT-020 | 2 |
| SAL-010 | 1 |
| ACC-020 | 1 |
| RPT-007 | 1 |

## Residual evidence categories

- Candidate exists in the worker manifest: exact test path and selector are listed in the CSV; architect review/disposition remains necessary before acceptance.
- The eight open keys with candidate rows are QUO-005.calculation, five PUR-017 axes, ACC-014.permissions, and AUX-074.physical_reads_writes. These are already authored and were not duplicated in this final pass.
- Open key has an existing architect witness pointer but no worker candidate: source is linked, but the current review still leaves semantic certification open.
- Open key has no exact witness pointer or candidate: the tested route, boundary, persistence effect, actor, or failure stage was not established in the available worker material.
- AUX-030 retry/concurrency/failure/restart: trace/clipboard is ephemeral; current fixture does not establish same-intent remote replay, overlapping requests, injectable failure at a write stage, or durable artifact restart behavior.
- AUX-074 invalid_boundary/failure_atomicity/reversal/cross_module: no invalid-input policy is established; the injected seed abort occurs before prior seed writes; no compensating reversal route exists; the sync snapshot witness tests other accounting mutations rather than default initialization output.
- ACC-014.reversal: the close operation has no reverse-close operation in the inspected owner route; blocking a journal reversal after close is a downstream guard, not reversal of the close.

## Worker branch file scope

Changed files from worker base `98e4ab7b` are listed by `git diff --name-only`; they are limited to audit JSON and test files. No application source file was changed. No tests, Analyzer, Build, application, or CI were run. Structural checks were limited to JSON parsing, ownership joins, file existence, execution state, and `git diff --check`.

Detailed per-key crosswalk: [`w2-final-crosswalk.csv`](w2-final-crosswalk.csv).
