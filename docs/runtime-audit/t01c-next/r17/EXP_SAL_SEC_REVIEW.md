# R17 EXP, SAL, and SEC Focused Review

Review base: `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`.

Execution status: `NOT_RUN`. No test, analyzer, build, app, or Actions invocation was made. These notes do not promote any central triage status.

## EXP-001: expense draft retry

The existing SQLite path carries a stable create request ID through the actual expense dialog and writer, with a durable replay receipt; the existing focused witness is `test/runtime_audit_r17_a01_w2_exp001_retry_idempotency_test.dart`. The source contract limits replay support to the SQLite-authoritative path. Non-SQLite fallback replay and end-to-end execution remain open.

## EXP-010: statement calculation and print retry

`test/runtime_audit_r17_a01_w3_exp010_calculation_test.dart` provides fixture-derived date/status/sign/balance/rounding expectations and checks an embedded font marker in generated PDF bytes. `test/runtime_audit_r17_a01_w3_exp010_retry_test.dart` covers same-request suppression, definite rejection retry, unknown outcome suppression, and pre-dispatch build failure. The print intent registry is process-local and bounded to 256 completed IDs; restart and evicted IDs can dispatch again. The PDF calculation witness does not decode glyphs through a ToUnicode map, and neither witness was run here.

## EXP-011: individual expense calculation and print retry

`test/runtime_audit_r17_a01_w3_exp011_calculation_test.dart` derives original/reference amount and currency strings and checks PDF bytes plus an embedded font marker. `test/runtime_audit_r17_a01_w3_exp011_retry_test.dart` covers overlap, accepted/rejected/unknown results, and a pre-dispatch build failure. Its outcome registry is process-local and bounded to 256 completed IDs. The PDF helper extracts literal strings from streams; it does not apply the embedded font's ToUnicode mapping. The focused tests were not run.

## SAL-015: add product/unit to sale cart

The indexed `_addProduct` path calls `canSell`, mutates the current cart, and queues active-draft persistence; the quick-grid physical-I/O witness checks the SQLite sale and stock preimage, and the restart witness opens a fresh store after persisting an unposted draft. The independent rows remain unchanged before posting. Both witnesses are authored but `NOT_RUN`; they do not establish barcode/search route coverage or posted-stock behavior.

## SAL-019: share/export sale invoice PDF

The existing share calculation witness uses a fixture with explicit USD/LBP rates and upward LBP rounding and checks generated shared bytes for expected amounts. The declared dependencies provide PDF generation and platform dispatch but no PDF text extractor. Current literal-string assertions do not prove glyph-to-Unicode rendering through the embedded font's ToUnicode map. The share UI is gated by `salesExport` and coalesces overlapping shares per store/sale. This review adds propagation of the platform's `sharePdf` Boolean result to the UI action handler: `false` now surfaces as a failed dispatch so the user can retry. The platform Boolean only describes dispatch acceptance; it cannot prove which OS target received or retained the file. The added result-boundary witness is authored and unrun.

## SEC-014: check device resume status while suspended

The explicit pre-auth resume action has no local actor/action permission gate. D08 requires least privilege but the approved decision record does not specify which actor may initiate this action before a session exists; the affordance itself is not authorization evidence. LAN source describes the resume response and local clear path. The selected Direct peer adapter path does not currently clear the local suspension projection after ACK. The actual LoginGate action has no injected engine/Host receiver seam, so normal-path ACK/readback, failure-atomicity, sync receiver, and transport concurrency cannot be witnessed deterministically. Existing local SQLite suspension read/write/restart evidence covers only the local projection, not the route's network I/O. Keep authorization and transport/receiver findings open; do not mark executed.
