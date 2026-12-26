# M03-W2 production round 03

The current architect ledger was checked before work. `AUX-045.concurrency` remains an open `MISSING` key on M03-W2; its accepted neighboring key `AUX-045.retry_idempotency` was not revisited.

The new widget candidate seeds and opens a saved assistant conversation, issues two New Chat taps before pumping the resulting UI state, then checks that the new-chat view is active while SQLite still contains exactly one conversation and its original turn. This targets the concurrent New Chat transition and its persisted-history invariant. It does not claim runtime success; execution remains `NOT_RUN`.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; no runtime introspection is available in this session.

No application code changed. No test, analyzer, build, app, or action was run.
