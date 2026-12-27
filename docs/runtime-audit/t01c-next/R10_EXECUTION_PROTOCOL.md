# R10 — execution, not another inventory

Current ledger: 3428 / 3059 accepted statically / 369 open, all NOT_RUN. Use the current central branch `audit/t01c/next/architect-delivery` at its newly published R10 head; previous reports are reference only. No main merge, no CI/Actions, no test/analyzer/build/app execution. Do not alter central requirements yourself. Do not certify runtime success.

## Canonical ownership

- CENTRAL_CLASSIFICATION_REVIEW: 16
- CENTRAL_CONTRACT_IMPLEMENTATION: 75
- CENTRAL_REPAIR: 43
- ENVIRONMENT_HOLD: 9
- M01: 72
- M02: 43
- M03: 111

43 primary implementation defects remain central. The additional 16 R9-only defect classifications are a separate central source-trace queue: they are not confirmed defects and must not be double-counted. Use R9's more specific source-trace/evidence/test/decision categories in other rows; these refine the original routing rather than restarting the inventory. The 75 contract rows require checking the mapped decision status, not assuming all 75 have approved detailed implementation. Preserve owner-approved D01–D09 rules from R9; central resolves implementation details, does not reopen approved decisions without specific evidence. Environment hold rows are not assigned as executable witness work.

## Work that already exists — do not re-inventory

- `audit/t01c/next/central-defect-remediation-r1` @ `693ffd89108bb3f9dd209a2efdf54599fc5781c1`
- `audit/t01c/next/arch-m01-r3` @ `1ec33ab997b982d3f2b26d1abdb215b9dab624b4`
- `audit/t01c/next/arch-m02-r3` @ `6f8f299bafd04e55768bb37295182a048cc38dac`
- `audit/t01c/next/arch-m03-r3` @ `5207de68b23a7bafdfb22a0fa3827d78820d99d1`

Central architect: continue actual application fixes from the repair branch head listed above (do not recreate the 11 candidates). SET-018.failure_atomicity now has the extended witness at 693ffd89108bb3f9dd209a2efdf54599fc5781c1; verify and submit this exact candidate for central integration without rewriting it. Continue immediately with SET-009 / SET-012 / SET-014 / SET-015 / SYS-018; then SEC-003/006/009 and SYS-029/031. Resolve other original defects in small scoped transactions; use R10 routing, separate 16 disputed rows, and owner-approved D01–D09 decisions. Include the exact failure oracle and successful path, runtime and durable postimages, and applicable audit/outbox/secret storage behavior. Commit source and regression test together, with ledger unchanged. Do not stop the whole queue for a blocked row.

M01/M02/M03: use own rows in R10_EXECUTION_ASSIGNMENTS.csv. Start batch 1, 20 exact IDs each (or fewer for last batch). Use prior R3 report and evidence register instead of recreating them; create a fresh R4 branch from current R10 central head, preserve R3 links and selectively import only reviewed relevant witness changes. For each ID: read indexed operation + existing witness, write/extend exact focused regression or provide independently checked pinned existing witness with exact source/selector and SHA-256. If source defect/policy/environment actually prevents it, record exact boundary, evidence and referral; continue with next row immediately. No application code edits for M01-M03; central handles them. No new blanket inventory or report-only closure. At least one actual test or concrete reviewed witness per feasible row. Commit batches of 5–10; update checkpoint after each push with candidate IDs, paths, selector, revision, SHA-256, and next row. After batch 1 proceed automatically through batch 2 and subsequent assigned rows while capacity permits. Stop only on assignment exhaustion, user instruction, actual platform limit or all remaining rows individually blocked. Never claim a row accepted without central review. If interrupted, leave exact last and next IDs, not a new audit of all 369.

Central review: review each new test against exact axis and source; integrate only conflict-free reviewed source/witness and pin it, recalculate all ledger projections atomically when promoting to ACCEPTED_NOT_RUN, never PASS. Preserve historical counts separately. No bulk acceptance from presence of a test.
