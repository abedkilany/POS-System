# M03-W2 production round 32

- Requested model: `gpt-6-luna / high`.
- Runtime model and reasoning configuration: unverified; runtime introspection is unavailable.
- Execution: `NOT_RUN` (test, analyzer, build, application, and actions were not invoked).

## AUX-070.retry_idempotency

The Settings import path assigns a fresh timestamp-based `host_restore_rebuild_*` command ID and records a new `restore_snapshot_ready` sync change on every Host restore. The route has no stable backup-import operation ID or retry token. Replaying the same archive is therefore a new restore operation with a new command, not a supported replay of one stable intent. A product-cardinality assertion alone would overlap the accepted normal import witness and would not establish idempotency of the generated command/publication. No distinct idempotency witness is claimed; the retry contract remains unestablished.

## AUX-077.cross_module

The only persisted consumer side effect in the timer route is local Host Registry adoption from the consumed status response. W1's accepted `AUX-077.sync` witness already asserts the exact response fields and saved Host Registry values, so another witness for that consumer would overlap it. No separate receiver mutation is performed by the monitoring status poll.

There is also a client wiring limitation in this checkout: the Settings card creates `DirectControlPlaneService(widget.store)` with no injected client, and the constructor defaults to `_RetiredDirectSyncHttpClient`. W1's status test wraps the widget in `http.runWithClient`, which does not replace that explicitly constructed client. Unless a different service seam exists in the W1 revision, a fabricated status response is not connected to this Settings callback and does not establish a real receiver response. `AUX-077.cross_module` remains open.

- Disposition: no new behavioral declaration was added for either key; the supported persisted retry/receiver contract is absent or already covered by the accepted local adoption witness.
