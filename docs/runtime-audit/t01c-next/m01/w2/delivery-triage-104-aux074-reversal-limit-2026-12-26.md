# M01-W2 AUX-074 reversal scope correction — 2026-12-26

This note supersedes the `AUX-074.reversal` proposal in triage #103. Static review of the exact failure witness shows its trigger aborts the first default-account insert (`test/runtime_audit_w03_accounting_behavior_test.dart:1343-1353`; trigger on `acc_assets` at `:1335-1341`). It then removes the trigger and retries initialization (`:1355-1367`). That is a useful clean-start recovery witness, but it does not establish compensation after earlier seed rows committed or an inverse for a successful initialization.

Therefore retain `AUX-074.reversal` at current `PARTIAL / AXIS_NOT_INDEPENDENTLY_CERTIFIED`, with execution `NOT_RUN` and no acceptance. No source, test, or central ledger changes are proposed. The separate `AUX-074.invalid_boundary` candidate from #103 remains under parent review.
