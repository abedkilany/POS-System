# M03-W2 production round 21

The current architect ledger lists `SYS-006.reversal` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch targets a failure after all Host snapshot chunks are received and applied, but before the Client can persist the applied-generation marker.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_rebuild_marker_failure_reversal_test.dart` — `M03 failed post-import marker write exposes applied snapshot without reversal`. It creates a Host snapshot and a conflicting Client preimage, then uses a SQLite trigger to abort the `applied_host_snapshot_generation_lan_*` marker write. The test expects repair to return failure while the imported Host product remains, the Client-only product is gone, the Client device identity and old pull cursor remain, and no marker or ACK is persisted.

This is a candidate for the failed-rebuild reversal boundary and is expected to document a post-import split if the authored assertions hold. It does not prove successful compensation or runtime behavior; execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
