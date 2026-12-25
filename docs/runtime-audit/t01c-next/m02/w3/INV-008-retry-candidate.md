# INV-008.retry_idempotency candidate

Added a NOT_RUN sequential replay candidate for `setExpiryBatchStatus`: create one active expiry batch, submit the same `blocked` status twice, then directly query the durable batch version/status and both sync-event payloads. The expected outcome is the blocked state with version incremented twice and two status events carrying the same batch ID/status.

The public operation accepts no caller request identity and the service writes a new timestamped status event on each call. This characterizes repeated local effects; it does not distinguish a network retry from an intentional repeated status request or establish a receiver deduplication contract. Keep MISSING / NOT_RUN pending independent review and approved replay semantics. No tests or runtime actions were run.

References: `lib/data/app_store_inventory_count_reversal_batches.dart:286-312`; `lib/core/services/batch_inventory_service_methods_01.dart:205-237`; `lib/data/app_store_persistence_sync_core_outbox.dart:92-160`.
