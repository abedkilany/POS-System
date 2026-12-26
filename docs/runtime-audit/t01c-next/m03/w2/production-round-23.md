# M03-W2 production round 23

The current architect ledger lists `AUX-002.invalid_boundary` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers rejection of a downloaded Windows installer whose configured SHA-256 digest does not match its bytes.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_update_download_invalid_digest_test.dart` — `M03 invalid installer digest leaves no downloaded artifact or record`. A loopback server returns a controlled payload while the selected release carries a deliberately mismatched digest. The test expects a `StateError`, one request, no retained installer file, no persisted installer path, and a non-downloading service state. The test is Windows-gated.

This covers only the artifact integrity boundary; it does not cover malformed manifests or update checks. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
