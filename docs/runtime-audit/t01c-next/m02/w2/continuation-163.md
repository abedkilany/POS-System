# M02-W2 continuation 163

**Prior head:** `8de4b77447550e878782aa86562296cbd60f0606`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** strengthened the existing unrun SET-015 repeated-save witness. No test, analyzer, build, application, or Actions execution. `SET-015.retry_idempotency` remains MISSING / NOT_RUN.

## SET-015 negative-cash policy replay

The candidate repeats one desired `allowNegativeCashBalance` profile update and now checks the exact profile JSON in both `settings` and `local_key_values`. It verifies two distinct store-profile event IDs and matching policy payloads, then checks each event's `pending_sync_changes` and `sync_queue` row cardinality against `is_synced`. Both operations still create independent event identities; the profile owner accepts no stable caller replay identity. This is duplicate-effect characterization, not an idempotency result.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and remains NOT_RUN.
- No test, analyzer, build, app, or Actions execution.
