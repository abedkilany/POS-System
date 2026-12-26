# M02-W2 continuation 172

**Prior head:** `80a83d72b5c178b362cd1668e25b5d63cc5d7a90`.

**Execution:** recorded the UI sync witness locator and environmental blocker reference. No test, analyzer, build, app, runtime, or Actions execution.

## `SET-012.sync` evidence locator

- Test revision: `80a83d72b5c178b362cd1668e25b5d63cc5d7a90`
- Path: `test/runtime_audit_t01c_m02_w2_settings_printer_physical_test.dart`
- Selector: `AUD-T01C-M02-W2-SET-012-PH-02 Settings printer save persists exact invoice defaults`
- Lines: 18-143; sync-specific assertion block at 103-142
- Full-file SHA-256: `5c815384afe2f17c6e746fc710fd209937c4bfb6aa676e3fdaeaf5bae1759bc3`
- Fixture: phase-5 SQLite store with explicit settings-view/manage session; actual Settings > Printers edit/save route.
- Expected result: one new durable store-profile event with the exact invoice print settings; event-linked pending/outbox rows agree with `is_synced`.
- Status: PARTIAL / NOT_RUN; no remote receiver or ACK assertion.

## `INV-031.invalid_boundary` disposition

- Current disposition: BLOCKED / ENVIRONMENT / `W12-HIDDEN-INDEX`.
- Exact source: `lib/features/inventory/warehouse_transfer_page.dart:144-148`.
- Supporting prior W2 review: `docs/runtime-audit/t01c-next/m02/w2/continuation-46.md` covers the local add/remove reversal and distinguishes it from a stale-row/index boundary.
- Missing contract: define a reachable stale-row/stale-draft interaction and its expected outcome, or obtain authoritative applicability adjudication. No test is claimed.
