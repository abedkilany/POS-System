# M02-W2 continuation 160

**Prior head:** `06795418a0040c13fa1138ea0e802423a9c249b0`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** strengthened the existing unrun SET-012 repeated-save witness with exact profile and outbox observations. No test, analyzer, build, application, or Actions execution. `SET-012.retry_idempotency` remains MISSING / NOT_RUN.

## SET-012 repeated print-profile save side effects

The same desired print profile is saved twice. The candidate now checks that `settings` and `local_key_values` contain the same exact profile JSON, both new `sync_events` rows carry the exact print settings, and the two event IDs are distinct. For each event, it also checks the `pending_sync_changes` and `sync_queue` cardinalities against `is_synced`. The single profile row with two event records is still duplicate replay behavior, not idempotency; `updateStoreProfile` provides no stable caller request ID.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and remains NOT_RUN.
- No test, analyzer, build, app, or Actions execution.
