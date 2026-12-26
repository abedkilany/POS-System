# M03-W2 production round 18

The current architect ledger lists `AUX-067.cross_module` as M03-W2 / `MISSING`, with no accepted witness, worker claim, or existing candidate. This batch covers automatic Direct Host signaling-listener restart while Host business work is pending.

Candidate declaration: `test/runtime_audit_t01c_m03_w2_direct_listener_restart_preserves_outbox_test.dart` — `M03 automatic Direct listener restart leaves pending Host outbox unchanged`. The test creates one pending Direct Host change and queue item, starts the loopback signaling listener, closes its WebSocket, and waits for the listener's automatic reconnect. It asserts the repeated requests are limited to `/api/sync/ice-config` and `/api/sync/realtime`, and that pending change IDs, queue serialization, and durable sync JSON match their pre-restart values.

This is a scoped cross-module candidate for listener recovery without replaying the business mutation. Execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; runtime introspection is unavailable in this session.

No application code changed. No test, analyzer, build, app, or action was run.
