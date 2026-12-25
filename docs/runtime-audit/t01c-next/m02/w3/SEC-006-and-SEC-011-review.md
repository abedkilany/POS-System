# Independent static reviews: SEC-006 and SEC-011

Reviewed W2 commit `8b1cae4c05013b8b84a2ada32f5d17543f7aa638` and W1 commit `4692c2d6dc7a97e0ab3adc4f98de2a617edf0238`. No test or runtime actions were run; statuses remain `NOT_RUN`.

## SEC-006.failure_atomicity — MISSING / NOT_RUN

W2's reload assertions follow trigger removal. Before reload, the failed delete has removed the user from memory and staged a delete intent, but SQLite still has the active row and no durable delete event/queue row. Reload restores the active user from SQLite and discards the non-durable intent. This is a characterized split and reload result, not atomic failure behavior. The source/fixture does not establish an owner-approved contract that reload is the intended recovery, so preserve MISSING / NOT_RUN.

Refs: `lib/data/app_store_identity_users.dart:620-640`; `lib/data/app_store_persistence_sync_core_outbox.dart:92-160`; W2 test `test/runtime_audit_w16_security_accounts_test.dart:560-650`.

## SEC-011.retry_idempotency — MISSING / NOT_RUN

W1 strengthens a local repeated `recoverOnlineStoreOwnerIdentity` call by comparing both `settings.app_identity_v1` and its `local_key_values` mirror to the in-memory postimage. The same arguments preserve one owner ID but rehash the password and advance identity/owner timestamps. This tests the local helper; it does not replay a remote control-plane recovery response. The helper has no request identity, and no replay contract defines whether repeated timestamp/hash updates are acceptable. Preserve MISSING / NOT_RUN.

Refs: `lib/data/app_store_access_auth.dart:298-413`; W1 test `test/runtime_audit_t01c_m02_w1_owner_recovery_retry_idempotency_test.dart:15-125`.
