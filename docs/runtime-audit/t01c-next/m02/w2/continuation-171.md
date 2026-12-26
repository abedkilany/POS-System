# M02-W2 continuation 171

**Prior head:** `384566dbdf7c8346c3c82f398d55b041b39fc13d`.

**Execution:** completed a source review for `INV-031.invalid_boundary` and strengthened the actual Settings UI witness for `SET-012.sync`. No tests, analyzer, build, application, runtime, or Actions were run. `INV-031.invalid_boundary` remains BLOCKED / NOT_RUN; `SET-012.sync` remains PARTIAL / NOT_RUN.

## SET-012 print-settings sync envelope

The existing `AUD-T01C-M02-W2-SET-012-PH-02 Settings printer save persists exact invoice defaults` test drives Settings > Printers, grants settings permissions, and presses the route's Save action (`test/runtime_audit_t01c_m02_w2_settings_printer_physical_test.dart`). It already checked authoritative `settings.store_profile_v5` and compatibility `local_key_values` values. The case now captures the profile sync-event count before the UI save, then verifies exactly one durable `store_profile` update event, the exact sales-invoice format/printer/direct-print/copy fields in its payload, and event-linked `pending_sync_changes` / `sync_queue` counts according to `is_synced`.

This is the indexed UI owner route and a durable local outbox witness. It does not exercise remote receiver application or ACK, so `SET-012.sync` stays PARTIAL / NOT_RUN.

## INV-031.invalid_boundary hidden index

The central row is `BLOCKED / ENVIRONMENT / W12-HIDDEN-INDEX`, not a generic missing test. The indexed function is “Remove product from warehouse-transfer draft”; the source points to `lib/features/inventory/warehouse_transfer_page.dart:144-148`. The public UI action is bound to a rendered draft row, not a numerical-index entry point. The requirement's basis asks for a draft line identity/positive quantity/unit-conversion boundary, but the reviewed key reason specifically identifies the unavailable public numerical-index case and asks for a reachable stale-row/stale-draft interaction or authoritative applicability adjudication. Existing `INV-031.reversal` coverage checks removal of an added local draft line only; it does not provide a stale-row outcome.

No source-only assertion can choose the reachable stale interaction or the expected outcome. Keep this key blocked pending a defined reachable case or owner applicability decision; no test was duplicated or added.

## Structural checks

- `git diff --check` passed.
- `evidence.json` parses as JSON and has a `SET-012.sync` claim pointing to the actual UI save witness.
- No test or runtime execution.
