# SEC-008.retry_idempotency candidate

Added a NOT_RUN behavioral candidate for replay of a role edit: create a baseline role, submit one edited role, then submit the same edited role again. It checks one durable role with the requested postimage and directly queries both durable update events for that role, requiring both payloads to carry the same ID, name, and permission set.

The owner generates a fresh timestamp and sync event for each update and has no caller replay ID. This is duplicate-effect evidence; it does not establish whether a second update is an intentional edit or a retry, nor remote deduplication behavior. Keep the requirement open pending independent review and a replay contract. No tests or runtime actions were run.

References: `lib/data/app_store_identity_users_authentication.dart:392-449`; `lib/data/app_store_persistence_sync_core_outbox.dart:92-155`; `test/runtime_audit_t01c_m02_w3_role_replay_test.dart`.
