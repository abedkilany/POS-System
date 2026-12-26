# M02 architect static review — role delete and registration failures

Static source/test review only; no runtime command was run. Execution remains `NOT_RUN`.

## SEC-009.failure_atomicity — W1 candidate `3d5943a5`

An injected `user_roles.deleted_at` update failure occurs after the role is removed from the in-memory collection and a delete intent is staged. The test directly queries the raw role row, `sync_events`, `pending_sync_changes`, and `sync_queue`, then removes the trigger and reloads. The durable role is restored and the staged in-memory delete disappears. This is a concrete split and later reload result. Keep `PARTIAL` / `NOT_RUN`; no atomic rollback or approved compensation is established.

## SEC-013.failure_atomicity — W1 candidate `445f3b67`

A MockClient returns one successful remote registration, then a trigger rejects local `app_identity_v1` persistence. The witness checks unchanged identity settings and mirror preimages, no local owner row, the changed in-memory identity, and the returned remote token remaining in AccountAuthCache; reload restores local identity but keeps the remote token. This is a cross-boundary failure split, not compensation or a full registration atomicity result. Keep `PARTIAL` / `NOT_RUN`.
