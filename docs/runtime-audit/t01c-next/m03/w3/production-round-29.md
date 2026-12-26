# M03-W3 T01c Production Round 29 — manager-supported entry witnesses

## Scope and disposition

Updated the four Settings-entry proposals after closure review. The test full-file SHA-256 is `c228ca432e7bfffc36ae1aa8a75167a2c07a25cc47cfd6f5fdb09b3c40f251e1`; the shared fixture full-file SHA-256 is `108a753cc46ef70f6e0078fa43c1b0e84ab5a7c58650f0360348d0f4783c397a`. The source revision that includes the assertions is recorded in the follow-up metadata commit for this round.

- `AUX-031.normal` and `.invalid_boundary`: propose `ACCEPTED_NOT_RUN / TEST_ONLY`. The complete manifest case now asserts that the Settings action renders Install Update. The incomplete-manifest case now asserts that Check for updates remains rendered, with no latest update or installer path. The witness remains Windows-gated.
- `AUX-078.normal` and `.physical_reads_writes`: propose `ACCEPTED_NOT_RUN / TEST_ONLY`. Alongside cached-session refresh, the witness now mounts the Settings Sync entry with no account cache and exercises the local Host fallback entitlement request. It asserts one positive response, an enabled Direct capability switch, and an unchanged independent SQLite key/value snapshot with no account cache created.

These are worker proposals for central review; no central ledger update or runtime execution is claimed. Test assertions remain uncompiled and unexecuted. Exact per-key status, source, lines, scope limits, and fingerprints are in the four triage records.

## Scope counts

For the 52-key W3 scope, combined worker-proposed statuses are 38 `PARTIAL`, 4 `ACCEPTED_NOT_RUN`, 4 `MISSING`, and 6 `BLOCKED`. Proposed categories are 15 `UNRESOLVED`, 20 `TEST_ONLY`, 8 `IMPLEMENTATION_DEFECT`, 7 `ENVIRONMENT`, and 2 `FUNCTIONAL_DECISION`. The four accepted-not-run proposals remain pending central review.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted. Execution remains `NOT_RUN`.
