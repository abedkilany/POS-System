# T01 Coverage Matrix

T01c implementation is in progress on `audit/test-registry-v1`. The row-level function/axis matrix is in [LEGACY_CASE_REVIEW.json](LEGACY_CASE_REVIEW.json); [T01C_GAPS.csv](T01C_GAPS.csv) contains one row per uncovered REQUIRED function/axis. Source contracts and supporting-only cases do not count as behavioral coverage. All legacy and authored test cases remain `NOT_RUN`; no PASS is claimed.

## Reviewed inventory

- Functions documented: 383/383; risks documented: 67/67.
- Legacy declarations reviewed: 600/600 (451 behavioral, 144 source-contract-only, 4 integration routes, 1 supporting).
- Legacy function links: 576; 24 declarations are supporting-only without function coverage credit.
- Preserved/authored T01c scenarios: 379, all `NOT_RUN`; all 67 risk IDs have at least one authored scenario link.
- Authored scenarios classified as source-contract-only: 148; they receive no behavioral coverage credit.
- Duplicate IDs, unsupported behavioral claims, and dangling references: 0 each under the static validator.

## Required applicability coverage

There are 4,596 applicability slots: 3,428 REQUIRED and 1,168 N/A. Of REQUIRED slots, **999** have behavioral assertions planned (29.14%), and **2429** remain actionable gaps. Test execution is still `NOT_RUN`.

### Coverage by approved axis

| Axis | Planned / REQUIRED | Planned coverage |
|---|---:|---:|
| `calculation` | 78 / 161 | 48.45% |
| `concurrency` | 22 / 293 | 7.51% |
| `cross_module` | 151 / 319 | 47.34% |
| `failure_atomicity` | 44 / 270 | 16.30% |
| `invalid_boundary` | 104 / 373 | 27.88% |
| `normal` | 244 / 383 | 63.71% |
| `permissions` | 35 / 352 | 9.94% |
| `physical_reads_writes` | 169 / 381 | 44.36% |
| `restart` | 14 / 311 | 4.50% |
| `retry_idempotency` | 64 / 291 | 21.99% |
| `reversal` | 43 / 107 | 40.19% |
| `sync` | 31 / 187 | 16.58% |

### Coverage by function group

| Group | Planned / REQUIRED | Planned coverage |
|---|---:|---:|
| `ACC` | 73 / 237 | 30.80% |
| `AUX` | 88 / 673 | 13.08% |
| `BAR` | 0 / 40 | 0.00% |
| `CSH` | 60 / 123 | 48.78% |
| `CUS` | 31 / 77 | 40.26% |
| `DLV` | 14 / 36 | 38.89% |
| `EXP` | 37 / 183 | 20.22% |
| `INV` | 134 / 313 | 42.81% |
| `MFG` | 42 / 127 | 33.07% |
| `PRD` | 71 / 263 | 27.00% |
| `PUR` | 89 / 200 | 44.50% |
| `QUO` | 19 / 52 | 36.54% |
| `RPT` | 100 / 148 | 67.57% |
| `SAL` | 65 / 182 | 35.71% |
| `SEC` | 44 / 129 | 34.11% |
| `SET` | 52 / 207 | 25.12% |
| `SUP` | 22 / 57 | 38.60% |
| `SYS` | 58 / 381 | 15.22% |

These are planned coverage ratios derived from matrix rows. They do not establish that the tests pass or that unexecuted behavior is correct.
