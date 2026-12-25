# M02-W2 continuation 108

**Prior head:** `963ad1bb2308caa25e0f191e87d3829e70f3cf42`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** existing unrun retry candidate reviewed and source gap recorded; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-012.retry_idempotency` remains MISSING / NOT_RUN.

## SET-012 print-profile replay identity gap

The existing `AUD-T01C-M02-W2-SET-012-RI-01` invokes `updateStoreProfile` twice with the same desired sales-invoice print settings, confirms the durable profile row cardinality stays one, then observes two added `store_profile` update events whose payloads each carry the print settings (`test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart:14-100`). The public owner records and persists one update for each invocation (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`); outbox handling creates/enqueues the event without an exposed replay identity (`lib/data/app_store_persistence_sync_core_outbox.dart:145-160`).

This establishes repeated side effects, not idempotent retry behavior. No stable request identity or accepted replay contract distinguishes a retry from a deliberate second save. Keep MISSING pending a contract; witness is NOT_RUN.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
