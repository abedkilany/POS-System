# M02-W2 continuation 121

**Prior head:** `c41720e41aed99bb71050f54c10eb0d89133066e`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** failure witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `SEC-009.failure_atomicity` remains MISSING / NOT_RUN.

## SEC-009 role-delete outbox split

The existing candidate injects failure during the typed `user_roles` soft-delete after `deleteRole` removes the role from `_roles` and stages a delete SyncChange (`lib/data/app_store_identity_users_authentication.dart:451-489`). It now checks the role is absent from cache but remains active in the durable role table, exactly one delete intent exists in the in-memory pending list, the durable `pending_sync_changes` delete count is zero, and the durable role delete-event count is unchanged (`test/runtime_audit_w16_security_accounts_test.dart:621-680`).

This fully describes the observed failure divergence across owner cache, durable role row and local/durable outbox projections. It is not atomic rollback or compensation evidence. Keep MISSING / NOT_RUN pending an approved failure contract or recovery behavior.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; existing claim retained with stronger test content.
