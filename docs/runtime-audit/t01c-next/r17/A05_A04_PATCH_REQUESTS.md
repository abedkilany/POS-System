# A05 patch request to A04

## AUX-070.cross_module — invalidate Direct Host per-peer snapshot cache after restore

Owner: A04, `lib/core/services/direct_sync_protocol_service.dart` (Direct Host request protocol).

The selected-section restore path in `lib/data/app_store_backup_recovery_import.dart` updates the requested business data, records a new host restore generation and `restore_snapshot_ready` sync change, then notifies listeners. `DirectSyncTransportAdapter` creates one `DirectHostSyncEndpoint` per authenticated peer. That endpoint currently retains `_snapshotChunks` after the first `direct_client_snapshot_manifest` request and serves the cached chunks for later manifest/chunk requests. A peer already connected before restore can therefore keep reading the pre-restore product snapshot, while a newly created endpoint exports the current restored product.

Requested patch: invalidate and rebuild the endpoint's cached full-store chunks when the host restore generation or authoritative sync sequence changes. Preserve the current chunking contract and per-peer request flow. Add a focused endpoint witness that requests an initial manifest/chunks, imports one selected business section, then requests the same endpoint again and verifies the new payload; retain a customer or other unselected section to verify selected-import scope.

W1 authored `test/runtime_audit_r17_a05_w1_aux070_cross_module_test.dart` as source-backed negative evidence. It expects the local product/SQLite state to show the restored value and an unselected customer to remain unchanged; it also captures that the existing endpoint remains stale while a newly created endpoint exports the restored product. The witness is `NOT_RUN`; it does not claim runtime behavior or remote peer acknowledgement. A05 did not edit the A04-owned transport file.
