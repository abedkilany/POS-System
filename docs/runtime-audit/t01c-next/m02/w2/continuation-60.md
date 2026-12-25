# M02-W2 continuation 60

**Prior head:** `b28557ac61cac58f6c15ba0a4d9ec36db43f8761`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.permissions` remains MISSING / NOT_RUN.

## SEC-014.permissions source blocker

`lib/features/security/login_gate_page.dart:221-235` renders the suspended-client “check resume status” button whenever `_checkingSuspension` is false; no permission or actor predicate controls its availability. Its handler in `lib/features/security/login_gate_page_methods_01.dart:67-92` returns early only when `runtime.identity.isClient` is false, then invokes `UnifiedSyncFactory.activeEngine(widget.store).syncNow()`.

This screen may intentionally permit a suspended, unauthenticated client to check whether the host has resumed it. The inspected path does not state that policy or expose a restricted-actor decision seam. Therefore a source-only observation that the button is visible cannot establish authorized access, and a disabled-button expectation would be speculative. The concrete transport is selected by `UnifiedSyncFactory.activeEngine` (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`) without an injectable test engine. Kept the row open and recorded the policy and testability gap; no behavior or acceptance claim was added.
