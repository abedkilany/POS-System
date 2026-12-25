# M02 architect static review — failure postimages

Static source and test review only. No runtime command was run; all cases remain `NOT_RUN`.

## BAR-003.failure_atomicity — W1 candidate `32aa3625`

The UI callback processes products sequentially and awaits each `addOrUpdateProduct`. The trigger rejects the second product write. The witness compares cache with two durable product rows and sync state before and after, then drops the trigger and reloads. The first row retains its durable generated barcode; the second returns to its blank durable preimage. This is a concrete partial batch failure and later reload result. Keep `PARTIAL` / `NOT_RUN`; no atomic rollback or approved compensation is shown.

## SET-009.failure_atomicity — W2 candidate `06795418`

An injected identity settings write failure leaves the attempted device name in cache while the durable settings row and sync-event count remain at their preimages. After removing the trigger and reloading, cache returns to the durable device-name preimage. This documents a failure split and later reload result, not atomic rollback. Keep `PARTIAL` / `NOT_RUN`.

## SEC-006.failure_atomicity — W2 candidate `8b1cae4c`

A failed soft-delete leaves the user removed from cache with an in-memory delete staged while SQLite retains the active row and no durable delete event exists. Reload after trigger removal restores the active user and removes the staged delete. This is an observed split and explicit reload, not an atomicity/recovery contract. Keep `PARTIAL` / `NOT_RUN`.

## SEC-010.failure_atomicity — W1 candidate `f1c17661`

A failed support-reset user write leaves a changed password hash and updated timestamp in cache while SQLite retains the preimage; a subsequent reload returns the cached owner to the durable hash and timestamp. The local failure boundary is concrete, but the full support-reset remote/local recovery contract is not established. Keep `PARTIAL` / `NOT_RUN`.
