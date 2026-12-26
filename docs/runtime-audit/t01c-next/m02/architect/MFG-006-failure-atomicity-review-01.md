# MFG-006.failure_atomicity — manager static review

- Owner: M02 manager (unlaned direct assignment)
- Source revision reviewed: `0d94d3dd2004a11c8c8b7d2227c336b7c0d1510d`; implementation and existing test are unchanged from the linked baseline evidence.
- Previous status/category: `BLOCKED / IMPLEMENTATION_DEFECT`.
- Proposed status/category: `BLOCKED / IMPLEMENTATION_DEFECT` (`NOT_RUN`). This remains a source-backed hypothesis, not a runtime failure claim.

## Evidence

- Owner route and source: `lib/data/app_store_manufacturing_order_lifecycle.dart:62-85`. After constructing `updated`, it assigns `_manufacturingOrders[index] = updated` and appends an update event at `:62-68`; only afterward does it begin the SQLite transaction and upsert the order at `:71-82`.
- Deterministic candidate fixture: `test/runtime_audit_w13_manufacturing_test.dart:1025-1091` seeds a persisted open order at quantity 2 and installs a temporary trigger that aborts the order insert at quantity 7 (`:1044-1049`). After the expected error, candidate assertions read durable quantity 2 (`:1067-1071`), live cached quantity 7 (`:1072-1077`), an in-memory update payload at quantity 7 (`:1078-1084`), and unchanged durable sync-event count (`:1085-1090`).
- The witness isolates the SQLite owner route and identifies the exact divergence, but it asserts the observed pre-write mutation rather than the required rollback/recovery invariant. It cannot establish failure atomicity or an approved recovery contract.
- Existing test file SHA-256: `dfbdcb4da4a7e16d37ac0e646a86c71f4c2d0d82bc7e22f4744df562830b5326`.

## Disposition and remediation

Keep `BLOCKED / IMPLEMENTATION_DEFECT`. Expected invariant: if the authoritative SQLite upsert fails, durable and live order projections plus local sync intent must remain mutually consistent (or follow an owner-approved recovery contract). Minimal production direction for later authorization: stage cache/outbox changes until SQLite succeeds, or snapshot and restore them on transaction failure. A focused future witness should inject the failed upsert and assert the live order, independent durable row, in-memory outbox, and durable event rows all match the unchanged/recovered contract. No production code or test was changed or executed. The central independent reviewer must decide whether later implementation and test evidence satisfies acceptance.

