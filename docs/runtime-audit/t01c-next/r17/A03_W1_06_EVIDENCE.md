# W1-06 — SEC-014 concurrency evidence

- **Disposition:** `ENVIRONMENT` / `NOT_RUN`; no concurrency outcome is claimed.
- **Indexed action:** `LoginGatePage` “Check Resume Status”, `lib/features/security/login_gate_page.dart:223-234`.
- **Observed source behavior:** one page instance disables its button while `_checkingSuspension` is true and restores the control in the handler's `finally` block (`lib/features/security/login_gate_page_methods_01.dart:67-92`). This establishes a UI affordance guard for repeat taps in that instance only.
- **Boundary gap:** `_checkSuspensionStatus` has no independent in-flight guard and invokes `UnifiedSyncFactory.activeEngine(widget.store).syncNow()` directly. There is no injectable sync receiver or controllable delayed response at the indexed action, so a deterministic overlap test cannot distinguish two concurrent route invocations or verify Host ACK/readback behavior. The UI disabled state alone does not establish transport or cross-instance serialization.
- **Why no source patch was made:** `login_gate_page_methods_01.dart` is currently owned by W2 for SEC-010. Changing it here would conflict with that active file owner. A follow-up requires an agreed seam/ownership handoff, then an injected delayed sync result and overlapping action test with durable suspension state and feedback assertions.
- **Source SHA-256:** `login_gate_page.dart` `8e601c27edb1796c74e06399610b625557f16e99d8447eb718ef3c3a8f234e93`; `login_gate_page_methods_01.dart` `daa8ed05a10d53961cf095c972fff897233cff994df5ff2c2d2cba566f2f5c03`.
- **Execution:** `NOT_RUN`. No test, analyzer, build, or application was run.
