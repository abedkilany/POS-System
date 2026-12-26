# MFG-002.retry_idempotency — manager static review

- Owner: M02 manager (unlaned direct assignment)
- Source revision reviewed: `0d94d3dd2004a11c8c8b7d2227c336b7c0d1510d`; implementation and existing test are unchanged from the linked baseline evidence.
- Previous status/category: `PARTIAL / TEST_ONLY`.
- Proposed status/category: `PARTIAL / TEST_ONLY` (`NOT_RUN`). No static acceptance proposed.
- Central gap-triage reason: `W13_RECIPE_UPDATE_EVENT_ORACLE`; the central expectation is one persisted update event for the repeated intent.

## Evidence

- Owner route invokes `updateBillOfMaterials` in `lib/features/inventory/manufacturing_page_methods_01.dart:35` (registry source anchor carried by the central ledger).
- SQLite-authoritative implementation writes the BOM transaction first, then changes the in-memory BOM list, records a sync change, and awaits `_saveDirty(sync: true)`: `lib/data/app_store_manufacturing.dart:518-542`.
- Existing scoped witness and fixture: `test/runtime_audit_w13_manufacturing_test.dart:332-430`. It creates one BOM and product with catalog cost 4; five input units and four output units independently give line cost 20 and unit cost 5 (`:361-366`). It reloads the store and repeats the same edit (`:375-406`).
- The witness reads the durable `sync_events` table after the second call and asserts **2** update rows, explicitly describing one event per owner call (`:407-413`). The triage oracle expects **1** for this retry. The existing witness therefore does not support the required idempotency claim; it documents current duplicate-event behavior.
- Existing test file SHA-256: `dfbdcb4da4a7e16d37ac0e646a86c71f4c2d0d82bc7e22f4744df562830b5326`.

## Disposition and next evidence

Retain `PARTIAL / TEST_ONLY`: source and test are located, but the only linked replay assertion expects two durable updates where the central expected outcome is one. The DB event count is a real durable assertion and the fixture/replay use the owning store route, but the expectation is incompatible. A future isolated witness must run the same route twice with the same logical intent and assert one durable event plus the persisted BOM row and exact event payload; this review does not edit or execute it. No owner policy question is needed because the central oracle supplies the expected count.

