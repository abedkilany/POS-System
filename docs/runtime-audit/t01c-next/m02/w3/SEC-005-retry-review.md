# SEC-005.retry_idempotency independent review

Reviewed W2 commit `23d81e6c2c760147c55112a1a168e007e549c271` statically. No runtime/test execution; status remains `NOT_RUN`.

The candidate creates one non-system local user, captures the initial update-event count, then submits the same saved edit object twice. It queries the durable user row and expects the requested final fields. Its direct `sync_events` query expects two additional update payloads with those fields and two distinct `_syncV2.clientMutationId` values. Source constructs a new sync change before persistence for each owner call, and its mutation ID is generated from device/time/entity/operation; the owner API receives no caller replay identity. The candidate documents repeated effects in the local event log, but it does not establish whether the remote receiver will deduplicate or how a retry should respond. Keep `SEC-005.retry_idempotency` `MISSING` / `NOT_RUN` pending an approved replay contract; do not accept idempotency.

References: `lib/data/app_store_identity_users_credentials_persistence.dart:62-165`; `lib/data/app_store_persistence_sync_core_outbox.dart:92-155`; `lib/core/storage/sqlite/sync_sqlite_store.dart:86-145`; test `test/runtime_audit_t01c_m02_w2_user_edit_retry_test.dart:15-75`.
