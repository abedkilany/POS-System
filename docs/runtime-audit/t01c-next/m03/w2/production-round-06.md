# M03-W2 production round 06

The current architect ledger was checked before this candidate. `AUX-045.permissions` remains M03-W2 / W21 / `MISSING` / `NOT_RUN`, with no accepted witness or prior W2 report for this exact key. `AUX-045.concurrency` remains withdrawn; this case does not assert overlapping persistence or repeat its saved-history assertions.

The widget candidate applies a user with an empty permission set, enters unsaved draft text, and invokes New Chat. It checks the draft clears and the database remains without conversations or turns. This isolates the restricted actor's access to the exact New Chat action and its no-persistence boundary. It documents the current route outcome, but does not establish an owner-approved permission policy and is not an acceptance claim.

Worker disposition: treat this as a partial scoped witness only. The observed access path is specific to an actor with no grants, but the approved action/role contract is unresolved.

Required model setting: `gpt-6-luna` / `high`. Actual worker runtime model and reasoning effort: unverified; no runtime introspection is available in this session.

No application code changed. No test, analyzer, build, app, or action was run. Execution remains `NOT_RUN`.
