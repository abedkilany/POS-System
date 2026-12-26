# M03-W1 production round 31

- Candidate key: `AUX-025.sync` (latest ledger: MISSING, `tracking_lane=M03-W1`).
- Existing behavioral declaration: `test/runtime_audit_direct_host_push_acceptance_test.dart:14`.
- Exact partial evidence: a Direct Host endpoint receives the serialized `direct_client_push` request, returns the change ID in `ackIds` with no rejected rows, and the test reads the receiving Host product plus authoritative synced change.
- Limitation: this verifies the Direct protocol payload/ACK/receiver behavior but invokes `DirectHostSyncEndpoint` directly rather than reaching it through `UnifiedAutoDirectSyncController._tick()` and a live Client peer session. It cannot close the automatic controller-to-peer synchronization axis; keep PARTIAL/open if accepted. Existing declaration retained; no duplicate test was added. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
