# M03-W2 production round 05

The current architect ledger was checked before this candidate. `AUX-077.permissions` is M03-W2 / W20 / `MISSING` / `NOT_RUN`, with no accepted witness or W2 report for this exact key.

The widget candidate applies `settings.view` plus `sync.view` without `sync.manage`, seeds an active Direct pairing code, mounts Settings → Sync, and checks whether the actor can reveal the persisted code. Source review shows the reveal button is enabled without `sync.manage`; the new case records this restricted-actor access path for architect review. It is not evidence of an approved authorization policy and is not submitted as an acceptance. The access contract must be resolved before this key can close.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; no runtime introspection is available in this session.

No application code changed. No test, analyzer, build, app, or action was run. Execution remains `NOT_RUN`.
