# M03-W1 production round 33

- Candidate key: `AUX-024.concurrency` (latest ledger: MISSING, reassigned to `tracking_lane=M03-W1`).
- Behavioral declaration: `test/runtime_audit_t01c_m03_w1_auto_lan_sync_concurrency_test.dart`.
- Selector: start a Direct-independent LAN Client controller with auto-sync disabled, enable it and mutate local work to initiate a Client push, hold the first `/changes/push` request, then let a second pending-work debounce trigger overlap. Assert exactly one push is in flight, release it, and verify the Host ACK drains the pending queue.
- Scope/limitation: this uses the real `UnifiedAutoLanSyncController` trigger and a local HTTP Host boundary; it covers overlapping controller ticks through the push/ACK stage, not concurrent Host server processing. Static review only; execution remains `NOT_RUN`.
- Model setting: requested `gpt-6-luna / high`; actual runtime model/effort were not introspectable and are unverified.
- No application code changed. No tests, analyzer, build, app, or actions were run.
