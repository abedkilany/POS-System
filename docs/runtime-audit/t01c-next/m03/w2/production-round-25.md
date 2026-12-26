# M03-W2 production round 25

The current architect ledger lists `AUX-002.restart` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers persistence of a downloaded installer record across a file-backed local-store reopen.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_update_download_store_restart_test.dart` — `M03 downloaded installer record survives local-store reopen`. A Windows-gated loopback download writes a controlled installer artifact and record. The test closes the file-backed M03 fixture, opens a fresh fixture over the same SQLite file, and asserts the reopened AppUpdateService resolves the same path and the artifact bytes remain intact. The server should receive one GET.

This covers local service/store reopen, not a full operating-system restart or installer launch. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
