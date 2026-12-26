# T01c central reconciliation — 2026-12-26

**State: PAUSED / OPEN. Execution: NOT_RUN.** Owner authorized administrative repairs only; this reconciliation does not restart agents, alter application/test code, execute tests, run analyzer/build/application/Actions, merge branches, or close T01c. No live runtime model or agent-stop verification is available.

## Canonical ledger

`requirements.csv`, `gaps.csv`, `summary.json` and `evidence.json` in this directory now reflect the same central ownership-based snapshot. The prior four source ledgers are preserved at their pinned commits:

- Central input: `d837cbde97f5a559f6029b949c98a66b1135ea1d`
- M01: `f70b49f1e52d7165e42d352fc64e47aff15f1285`
- M02: `0d94d3dd2004a11c8c8b7d2227c336b7c0d1510d`
- M03: `21992f8889976dc2c9a5988d39f2944eca8e1af2`

Each source contained the same 3,428 unique requirement IDs and unchanged tracking ownership. For each ID, use the complete row from its tracking manager's pinned ledger, or the central input if unassigned. All 928 additional static acceptances already existed on those manager branches; no new semantic acceptance was granted in this reconciliation. Evidence is gathered from the same owning snapshots, retaining scoped historical cases and decisions; individual manager source artifacts remain accessible at the pinned SHAs. The ledger's `after_status` is authoritative over historical decision/claim fields.

| Scope | Total | Accepted | Partial | Missing | Blocked | Open |
|---|---:|---:|---:|---:|---:|---:|
| Central unassigned | 1249 | 1249 | 0 | 0 | 0 | 0 |
| M01 | 899 | 791 | 42 | 51 | 15 | 108 |
| M02 | 644 | 512 | 88 | 26 | 18 | 132 |
| M03 | 636 | 452 | 129 | 45 | 10 | 184 |
| Total | 3428 | 3004 | 259 | 122 | 43 | 424 |

Coverage: **87.63%**, composed of 3,004 static acceptances. Before reconciliation the central ledger contained 2,076 accepted and 1,352 open (60.56%). Every execution is NOT_RUN. There are 74 open mandatory rows marked as historical planning gaps, and 298 historical dispositions remain RESOLVED_PARTIAL (23 additional-support, 275 preserved owner-partial; zero approved closed). Do not conflate the 298 with 424 mandatory gaps.

## Manager corrections

### M01

Final batch 51 and worker stop were explicitly reported. The 14-file archive `dab232289a02106d58cc666a4f0b515d871ea6de` is preserved. Comparing Git blob IDs against accepted witness revisions shows 12 files already exactly identical to accepted witness files; no independent new work should be charged for these duplicates. Two files have different blob IDs from the cited accepted version: `test/runtime_audit_t01c_m01_w3_sale_unit_calculation_test.dart` and `test/runtime_audit_t01c_m01_w1_aux074_physical_reads_test.dart`. Review only their delta against the already accepted versions if relevant to a remaining open obligation. No new acceptance or execution; archive commit untouched.

### M02

Five accepted locators from the original M02 snapshot returned GitHub 404 on their old commit refs. Each replacement was fetched from the existing worker branch and the full source SHA-256 and exact selector matched the stored ledger fingerprint. Only the reference changed; no case outcome or acceptance changed. The original refs remain documented below and in `evidence.json` / `summary.json`.

| Requirement | Unresolvable original | Verified replacement |
|---|---|---|
| `PRD-023.restart` | `248811014fb5a2ea8c2d7d02e3feae3be0295d70` | `4cec6035c0abbbf4ab051336309a711c424b2c1d` |
| `INV-003.normal` | `880b663b8510fb31f3a869d67ead44fb44786133` | `082a41fd48e8ee83d85051bbe3a3e0b623811aa3` |
| `INV-010.physical_reads_writes` | `78e2db27614a76fe941226510c011d420e90993c` | `4cec6035c0abbbf4ab051336309a711c424b2c1d` |
| `MFG-012.normal` | `e0e3803549cf51f38acb1570b48c1ee650f88f10` | `5474dab379d7fa724ba88f104373562ec84f4aec` |
| `MFG-012.physical_reads_writes` | `76d3593e92ccefa0dc5423e5b95a593bc2061da7` | `5474dab379d7fa724ba88f104373562ec84f4aec` |

The source M02 summary contains stale embedded architect metadata; take the pinned input SHA above as the source, not the old embedded value. Earlier worker stop documented; no independent live status verification.

### M03

The old summary's 763 keys were the original `t01c-management/WORKER_ASSIGNMENTS.json` scope. At the actual M03 head, that old scope has 616 accepted, 96 partial, 45 missing, 6 blocked = 147 open. It includes 231 unassigned accepted rows already included in the central baseline, and excludes 104 current M03 tracking rows (67 accepted, 33 partial, 4 blocked). Therefore the authoritative current 636-key tracked scope has 452 accepted and 184 open. No row ownership or status was changed. The final session-close section preceded continuations 79–82; final live stop is not independently verified. Owner reports stopped; keep paused.

## Remaining work classification

`gap-triage.csv` lists each of the 424 open keys, its actual source reason, ownership, provisional primary category, and next step. Classification is a conservative planning assessment based on existing recorded evidence, not a new semantic review of the application. IMPLEMENTATION_DEFECT means a source-backed suspected defect or missing implementation, not a runtime failure; authority to alter production remains separate. UNRESOLVED is deliberately used for generic or insufficient evidence. No remaining pair is closed here.

| Category | Count |
|---|---:|
| FUNCTIONAL_DECISION | 32 |
| UNRESOLVED | 286 |
| IMPLEMENTATION_DEFECT | 69 |
| TEST_ONLY | 26 |
| ENVIRONMENT | 11 |

Before resuming: review the two M01 deltas against open keys; validate suspected defects and functional-decision items; prioritize safe test-only evidence work, resolve environmental seams, and investigate unresolved rows. Do not duplicate existing witnesses. T02 code/expected-value review, T03 isolated Windows tests, T04 fixes, and T05 final regression remain pending until authorized. 298 preserved historical cells require owner-approved disposition separately.

## Branch and evidence integrity

All 17 branch heads were verified against the input checkpoint. All 53 archived annotated tags were checked against the original SHA, 53/53 match. The read-only audit checked 1,199 distinct pinned revision/path combinations for the 3,004 accepted rows: 1,194 resolved at the original reference, and the five corrections above resolve with exact stored source hashes and selectors. This establishes file availability, not independent semantic validity of every test. 663 accepted-row primary paths were absent from current branch heads but remained available by historical refs. Test files remain dispersed; this commit consolidates the ledger, not the test source tree or manager branches. A future separately authorized test integration needs to materialize the accepted test suite before execution.

Current input refs (the central ref advances only to this documentation reconciliation commit):
- `android-apk-build`: `094091c0093b84ecaca57ff504cbd2655dcc2041`
- `audit/t01c/closeout/m02/w2`: `4cec6035c0abbbf4ab051336309a711c424b2c1d`
- `audit/t01c/closeout/m02/w3`: `082a41fd48e8ee83d85051bbe3a3e0b623811aa3`
- `audit/t01c/m04/branch-audit`: `4fb7f6fb3dcbdb9b17ced3d944a6f6e1b77e1fb0`
- `audit/t01c/next/architect-delivery`: `d837cbde97f5a559f6029b949c98a66b1135ea1d`
- `audit/t01c/next/architect-m02`: `0d94d3dd2004a11c8c8b7d2227c336b7c0d1510d`
- `audit/t01c/next/m01/architect-resume`: `f70b49f1e52d7165e42d352fc64e47aff15f1285`
- `audit/t01c/next/m01/w1-run-2026-12-25`: `76b140be54ff10d31305a467ae4d9032130254ee`
- `audit/t01c/next/m01/w2-run-2026-12-25`: `7d873f3bfcf1753af6224636f2b04dfd9832a28d`
- `audit/t01c/next/m01/w3-run-2026-12-25`: `8dc9984ab5fe4d562786aea3624ed6d189105421`
- `audit/t01c/next/m02/w1`: `5474dab379d7fa724ba88f104373562ec84f4aec`
- `audit/t01c/next/m03/architect-resume`: `21992f8889976dc2c9a5988d39f2944eca8e1af2`
- `audit/t01c/next/m03/w1-production`: `74d7cc02724d523b0c75395dc37005507ca40e6e`
- `audit/t01c/next/m03/w2-production`: `d9f17bdcc4934213ecb79b3b1370dae76af5464c`
- `audit/t01c/next/m03/w3-production`: `66ad262bc25c3d8ca1dfe8f9f6cccaefcedff19e`
- `audit/test-registry-v1`: `578b9281841d620c112d2af5b7b497e1e48a6f8c`
- `main`: `02b8cef554d2caf26b485b6813e366963d97ee49`

## Resume rule

Start at the current head of `audit/t01c/next/architect-delivery`, which supersedes the previous central freeze snapshot and stale branch-specific aggregate counts. Do not restart agents automatically. Existing manager and worker branches and archived tags stay unchanged. No application/test execution or integration merge without further authorization. Requested model gpt-6-luna/high; actual model and reasoning remain unverified.
