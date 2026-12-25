# M02-W2 continuation 161

**Prior head:** `1ef008d186ffad58e813782ca8be8824a2a9cd86`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** strengthened the existing unrun SET-014 repeated-save witness. No test, analyzer, build, application, or Actions execution. `SET-014.retry_idempotency` remains MISSING / NOT_RUN.

## SET-014 negative-stock policy replay

The candidate saves the same `allowNegativeStock` profile value twice. It now compares the exact JSON in `settings` and `local_key_values`, checks two distinct `store_profile` event IDs and matching payloads, and verifies each event's `pending_sync_changes` and `sync_queue` row counts against `is_synced`. The repeated operation still emits two events and the owner exposes no caller-supplied replay identity; this remains duplicate-effect evidence rather than idempotency.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and remains NOT_RUN.
- No test, analyzer, build, app, or Actions execution.
