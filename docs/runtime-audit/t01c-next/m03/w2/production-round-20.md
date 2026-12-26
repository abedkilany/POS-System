# M03-W2 production round 20

The current architect ledger lists `AUX-002.retry_idempotency` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers replay of one Windows update release download.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_update_download_retry_idempotency_test.dart` — `M03 retrying the same Windows update reuses one local artifact path`. It invokes `AppUpdateService.downloadUpdate` twice for the same version/build and URL, then verifies both calls return the same path, the bytes match the controlled payload, and `getDownloadedInstallerPath` returns that same path. The loopback server records two GETs, as expected for two download attempts; the candidate only checks stable local artifact and installer-record identity. The test is Windows-gated because the service rejects downloads on other platforms.

This does not establish server-side request deduplication or retry behavior after a partial transfer. Keep the witness scoped to stable local state and review as a candidate for `PARTIAL` unless broader retry semantics are owner-approved. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
