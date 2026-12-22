# T01c parallel execution preparation

State: PREPARED_NOT_LAUNCHED
Repository: abedkilany/POS-System
Pinned audit baseline: 578b9281841d620c112d2af5b7b497e1e48a6f8c
Central integration: audit/test-registry-v1
Preparation branch: audit/t01c/preparation

## Objective

Close all 2,429 remaining REQUIRED function-axis coverage gaps through behavioral tests; preserve the 999 existing planned coverage rows and 383 functions, 67 risks, and 3,428 REQUIRED slots. T01a/T01b stay CLOSED_STATIC. Do not advance to T02 until the independent final review accepts T01c. All tests remain NOT_RUN.

The assignment file `WORKER_ASSIGNMENTS.json` identifies every exact function ID and axis. The CSV and coverage matrix at the pinned baseline were independently matched: 2,429 unique gaps, no missing or duplicate allocation.

## Organization

One integration architect, three independently launched manager sessions (M01, M02, M03), and eight logical worker assignments per manager. GPT-6 Luna High is the owner's preferred model where available. Actual model and worker capacity must be reported accurately. Managers may launch all eight only when their environment supports it. Otherwise work through the eight assignments in automatic waves using the available concurrency; never wait for owner approval between waves. No time limit is imposed. The architect is the only authority who writes central registry records or integrates into audit/test-registry-v1.

| Manager | Gaps | Workers |
| --- | ---: | ---: |
| M01 | 863 | 8 |
| M02 | 803 | 8 |
| M03 | 763 | 8 |
| Total | 2429 | 24 |

| Manager | Worker | Scope | Gaps | High coordination axes* |
| --- | --- | --- | ---: | ---: |
| M01 | W01 | Sales | 117 | 69 |
| M01 | W02 | Purchases | 111 | 65 |
| M01 | W03 | Accounts and journals | 96 | 73 |
| M01 | W04 | Cash & cheques | 125 | 91 |
| M01 | W05 | Expenses transactions | 83 | 50 |
| M01 | W06 | Expense catalog & customer | 109 | 63 |
| M01 | W07 | Assets, reporting and persisted totals | 91 | 52 |
| M01 | W08 | Quotations, delivery, suppliers and document lifecycle | 131 | 86 |
| M02 | W09 | Catalog master data | 98 | 70 |
| M02 | W10 | Prices and barcode | 134 | 77 |
| M02 | W11 | Stock & expiry | 86 | 63 |
| M02 | W12 | Counts, transfers and traceability | 121 | 68 |
| M02 | W13 | Manufacturing & costing | 102 | 63 |
| M02 | W14 | Store configuration & currencies | 75 | 57 |
| M02 | W15 | Device settings & operational policy | 80 | 61 |
| M02 | W16 | Security & account | 107 | 72 |
| M03 | W17 | Backup operations and scheduling | 95 | 53 |
| M03 | W18 | Database tools and initialization | 94 | 46 |
| M03 | W19 | Sync pairing, transport and configuration | 90 | 54 |
| M03 | W20 | Host transfer and device lifecycle | 120 | 72 |
| M03 | W21 | Assistant conversations | 110 | 64 |
| M03 | W22 | Updating and subscriber admin | 85 | 40 |
| M03 | W23 | Diagnostics and startup observability | 61 | 27 |
| M03 | W24 | Recovery, restore and sync queue | 108 | 58 |

*Simple planning proxy: permission, retry/idempotency, concurrency, synchronization, restart and failure atomicity axes. Counts are not estimates of time.

## Launch and isolation

1. Architect verifies current audit branch HEAD equals the pinned baseline. If it advanced, reconcile gaps and revise the assignment before launching. Verify the preparation branch documents. Run only the existing read-only static validator on the baseline.
2. Architect creates the three manager integration branches at the same verified preparation HEAD. Each manager creates its eight worker branches per manifest. Use separate worktrees or cloud sessions, not competing checkouts of one working directory. Confirm actual worker capability and report launched/queued counts.
3. Managers allocate work by the listed function-axis pairs, retain existing coverage, and direct each worker to relevant source and focused tests under AGENTS.md. Reassignment must be recorded in an immutable or versioned handoff with old and new owner; no overlapping active ownership.
4. Each worker creates new test files under the assigned prefix and a single unique delivery JSON at the specified path. Workers may read existing shared helper files, but no worker changes existing shared tests, common fixtures, central registries or index files without explicit architect allocation. Prefer isolated helpers under the worker's prefix. If improving an existing test is necessary, manager requests unique file ownership from architect before editing; otherwise add focused new tests. Architect owns any shared helper changes and final file-index regeneration.
5. Managers review the code and individual claims before merging approved worker commits into their own integration branches. Rejected claims remain gaps. Record approved commit SHA and delivery path; assign corrections back to the worker. Do not modify the central registry, coverage matrix, gap CSV, checkpoint or TASK_QUEUE on worker/manager branches.
6. Architect integrates each accepted manager batch into the central audit branch with reviewed per-axis mapping updates, reconciles actual case declarations and reverse links, regenerates the file index as required by AGENTS.md, runs the static validator, and recomputes coverage. Push each accepted increment. No central merge to main and no PR that triggers Actions.
7. If available concurrency is less than eight per manager, the remaining worker packages are queued. As workers finish, start queued work and transfer ownership formally where appropriate. Do not claim worker activity unless actually dispatched. Continue through all independently actionable assignments; preserve checkpoints when platform limits interrupt work.

## Required delivery record (per worker)

JSON fields: workerId, managerId, baselineCommit, latestCommit (the test commit before the delivery metadata commit), exactAssignedPairs, claims, remainingPairs, potentialDefects, status, execution ("NOT_RUN"). Each claim names functionId, axis, unique caseId (use assigned prefix), testPath, test declaration, assertion evidence and independent expected behavior, fixture/setup, and related risk IDs. Declare all exact assigned pairs either claimed or remaining; no unsupported claims. Record any 298 historical partial unknown dispositions supported by the claim. Include account postings/inventory consequences and persistence checks when applicable. Define preconditions, settings, permitted and denied cases, failure injection, replay, restart, concurrency and sync behavior as applicable. Use deterministic fixtures, real application behavior via isolated test harness, and independent expected values.

Tests should combine related requirements through parameterized cases where they independently assert each claimed axis. Existing source-only tests are not behavioral coverage. Never replace tests with text checks, mocks that bypass the relevant behavior or duplicated production calculations. Potential defects must be documented separately from observed runtime failures.

## Acceptance and restrictions

- Test code, isolated fixtures, audit documentation, and static audit checks are in scope. No production/application code modification, no execution of Flutter/Dart tests, analyzer, build, app, GitHub Actions, or production access.
- Do not convert REQUIRED to N/A, count source contracts as behavioral, mark PASS without execution, merge to main, or delete branches.
- Managers verify unique case IDs, per-claim assertions and links. Architect verifies central matrix exact key coverage and no duplicate IDs, dangling references, unsupported coverage or unreviewed deliveries. All 298 partial unknown dispositions need mapped testable obligations; record the remaining limitations.
- Final gate: 3,428/3,428 REQUIRED rows supported, 0 outstanding gaps, 0 unsupported claims and dangling references, 0 duplicate IDs, test execution NOT_RUN, 0 application code changes, static validation success and independent semantic review, all work pushed. Only then record T01c CLOSED_STATIC and T02 ready.
- This preparation does not launch workers or managers, create their execution branches, change test code, or run any tests. The next action is coordinated launch of three managers from the verified preparation head.

## Context and reporting

Use GitHub checkpoints as durable state. Read only assigned function rows, relevant code and focused tests. Each worker records its active slice and remaining pairs after each batch. Managers keep separate status records and integration logs under `docs/runtime-audit/t01c-management/<manager>/`. Architect keeps central checkpoint, accepted coverage, real commit references, and per-manager written/reviewed/accepted/integrated counts. Recompute from data rather than trusting totals. No time estimates or activity claims without evidence.
